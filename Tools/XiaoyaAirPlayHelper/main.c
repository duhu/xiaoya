/*
 * XiaoyaAirPlayHelper
 *
 * Lightweight, GStreamer-free AirPlay mirroring protocol helper built on top of
 * UxPlay's libairplay (Bonjour/RTSP/FairPlay/RTP mirroring).
 *
 * Streams decrypted Annex-B H.264/H.265 video frames, raw AAC-ELD/AAC/ALAC/PCM
 * audio packets, and JSON session events to XiaoyaLauncher over a private local
 * Unix domain socket so the host renders natively via VideoToolbox & AudioToolbox.
 */

#include <arpa/inet.h>
#include <errno.h>
#include <math.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

#include "dnssd.h"
#include "logger.h"
#include "raop.h"
#include "stream.h"

#define XYAP_MAGIC 0x50415958U /* 'X','Y','A','P' in little-endian */
#define XYAP_HEADER_SIZE 24U
#define XYAP_MAX_PAYLOAD (16U * 1024U * 1024U)

enum {
    XYAP_TYPE_EVENT_JSON   = 1,
    XYAP_TYPE_VIDEO_FRAME  = 2,
    XYAP_TYPE_AUDIO_PACKET = 3,
    XYAP_TYPE_VOLUME       = 4,
    XYAP_TYPE_VIDEO_FLUSH  = 5,
    XYAP_TYPE_AUDIO_FLUSH  = 6,
    XYAP_TYPE_VIDEO_RESET  = 7
};

enum {
    XYAP_VIDEO_CODEC_H264 = 1,
    XYAP_VIDEO_CODEC_H265 = 2
};

static atomic_int g_stop = 0;
static atomic_int g_reset_httpd = 0;
static int g_sock_fd = -1;
static pthread_mutex_t g_sock_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t g_state_mutex = PTHREAD_MUTEX_INITIALIZER;
static int g_open_connections = 0;
static bool g_client_active = false;
static bool g_debug_log = false;

static void handle_signal(int sig) {
    (void)sig;
    atomic_store(&g_stop, 1);
}

static void put_u16_le(uint8_t *dst, uint16_t v) {
    dst[0] = (uint8_t)(v & 0xFFU);
    dst[1] = (uint8_t)((v >> 8) & 0xFFU);
}

static void put_u32_le(uint8_t *dst, uint32_t v) {
    dst[0] = (uint8_t)(v & 0xFFU);
    dst[1] = (uint8_t)((v >> 8) & 0xFFU);
    dst[2] = (uint8_t)((v >> 16) & 0xFFU);
    dst[3] = (uint8_t)((v >> 24) & 0xFFU);
}

static void put_u64_le(uint8_t *dst, uint64_t v) {
    put_u32_le(dst, (uint32_t)(v & 0xFFFFFFFFULL));
    put_u32_le(dst + 4, (uint32_t)((v >> 32) & 0xFFFFFFFFULL));
}

static bool write_all_locked(int fd, const uint8_t *buf, size_t len) {
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = write(fd, buf + sent, len - sent);
        if (n > 0) {
            sent += (size_t)n;
        } else if (n < 0 && errno == EINTR) {
            if (atomic_load(&g_stop)) {
                return false;
            }
            continue;
        } else {
            return false;
        }
    }
    return true;
}

static void send_packet(
    uint8_t type,
    uint8_t codec,
    uint16_t flags,
    uint64_t pts_micros,
    uint32_t meta1,
    const uint8_t *payload,
    uint32_t payload_len
) {
    if (payload_len > XYAP_MAX_PAYLOAD) {
        return;
    }

    uint8_t header[XYAP_HEADER_SIZE];
    put_u32_le(header + 0, XYAP_MAGIC);
    header[4] = type;
    header[5] = codec;
    put_u16_le(header + 6, flags);
    put_u64_le(header + 8, pts_micros);
    put_u32_le(header + 16, meta1);
    put_u32_le(header + 20, payload_len);

    pthread_mutex_lock(&g_sock_mutex);
    int fd = g_sock_fd;
    bool ok = false;
    if (fd >= 0) {
        ok = write_all_locked(fd, header, XYAP_HEADER_SIZE);
        if (ok && payload_len > 0 && payload != NULL) {
            ok = write_all_locked(fd, payload, payload_len);
        }
    }
    pthread_mutex_unlock(&g_sock_mutex);

    if (!ok) {
        atomic_store(&g_stop, 1);
    }
}

static void json_escape(const char *src, char *dst, size_t dst_cap) {
    if (!dst || dst_cap == 0) {
        return;
    }
    if (!src) {
        dst[0] = '\0';
        return;
    }
    size_t out = 0;
    for (size_t i = 0; src[i] != '\0' && out + 2 < dst_cap; ++i) {
        unsigned char c = (unsigned char)src[i];
        if (c == '"' || c == '\\') {
            if (out + 2 >= dst_cap) break;
            dst[out++] = '\\';
            dst[out++] = (char)c;
        } else if (c == '\n') {
            if (out + 2 >= dst_cap) break;
            dst[out++] = '\\';
            dst[out++] = 'n';
        } else if (c == '\r') {
            if (out + 2 >= dst_cap) break;
            dst[out++] = '\\';
            dst[out++] = 'r';
        } else if (c == '\t') {
            if (out + 2 >= dst_cap) break;
            dst[out++] = '\\';
            dst[out++] = 't';
        } else if (c < 0x20) {
            continue;
        } else {
            dst[out++] = (char)c;
        }
    }
    dst[out] = '\0';
}

static void send_event_json(const char *json) {
    if (!json) return;
    size_t len = strlen(json);
    send_packet(XYAP_TYPE_EVENT_JSON, 0, 0, 0, 0, (const uint8_t *)json, (uint32_t)len);
}

static void raop_log_cb(void *cls, int level, const char *msg) {
    (void)cls;
    if (!msg) return;
    if (level <= LOGGER_WARNING || g_debug_log) {
        fprintf(stderr, "[XiaoyaAirPlayHelper][%d] %s\n", level, msg);
        fflush(stderr);
    }
}

static void cb_conn_init(void *cls) {
    (void)cls;
    pthread_mutex_lock(&g_state_mutex);
    g_open_connections++;
    pthread_mutex_unlock(&g_state_mutex);
}

static void cb_conn_destroy(void *cls) {
    (void)cls;
    bool should_notify_disconnect = false;
    pthread_mutex_lock(&g_state_mutex);
    if (g_open_connections > 0) {
        g_open_connections--;
    }
    if (g_open_connections == 0 && g_client_active) {
        g_client_active = false;
        should_notify_disconnect = true;
    }
    pthread_mutex_unlock(&g_state_mutex);

    if (should_notify_disconnect) {
        send_event_json("{\"event\":\"client_disconnected\"}");
    }
}

static void cb_conn_feedback(void *cls) {
    (void)cls;
}

static void cb_conn_reset(void *cls, int reason) {
    (void)cls;
    (void)reason;
    bool should_notify_disconnect = false;
    pthread_mutex_lock(&g_state_mutex);
    g_open_connections = 0;
    if (g_client_active) {
        g_client_active = false;
        should_notify_disconnect = true;
    }
    pthread_mutex_unlock(&g_state_mutex);

    send_packet(XYAP_TYPE_VIDEO_RESET, 0, 0, 0, 0, NULL, 0);
    if (should_notify_disconnect) {
        send_event_json("{\"event\":\"client_disconnected\"}");
    }
    atomic_store(&g_reset_httpd, 1);
}

static void cb_video_reset(void *cls, reset_type_t reset_type) {
    (void)cls;
    (void)reset_type;
    send_packet(XYAP_TYPE_VIDEO_RESET, 0, 0, 0, 0, NULL, 0);
}

static void cb_report_client_request(void *cls, char *deviceid, char *model, char *name, bool *admit) {
    (void)cls;
    if (admit) {
        *admit = true;
    }

    char esc_name[256];
    char esc_model[128];
    char esc_device[128];
    json_escape(name ? name : "iPad / iPhone", esc_name, sizeof(esc_name));
    json_escape(model ? model : "", esc_model, sizeof(esc_model));
    json_escape(deviceid ? deviceid : "", esc_device, sizeof(esc_device));

    pthread_mutex_lock(&g_state_mutex);
    g_client_active = true;
    pthread_mutex_unlock(&g_state_mutex);

    char json[768];
    snprintf(
        json,
        sizeof(json),
        "{\"event\":\"client_connected\",\"name\":\"%s\",\"model\":\"%s\",\"deviceId\":\"%s\"}",
        esc_name,
        esc_model,
        esc_device
    );
    send_event_json(json);
}

static void cb_video_process(void *cls, raop_ntp_t *ntp, video_decode_struct *data) {
    (void)cls;
    (void)ntp;
    if (!data || !data->data || data->data_len <= 0) {
        return;
    }

    pthread_mutex_lock(&g_state_mutex);
    bool was_active = g_client_active;
    g_client_active = true;
    pthread_mutex_unlock(&g_state_mutex);
    if (!was_active) {
        send_event_json("{\"event\":\"client_connected\",\"name\":\"iPad / iPhone\",\"model\":\"\",\"deviceId\":\"\"}");
    }

    uint8_t codec = data->is_h265 ? XYAP_VIDEO_CODEC_H265 : XYAP_VIDEO_CODEC_H264;
    uint16_t nal_count = (data->nal_count > 0 && data->nal_count < 65535) ? (uint16_t)data->nal_count : 0;
    send_packet(
        XYAP_TYPE_VIDEO_FRAME,
        codec,
        nal_count,
        data->ntp_time_remote,
        0,
        data->data,
        (uint32_t)data->data_len
    );
}

static void cb_audio_process(void *cls, raop_ntp_t *ntp, audio_decode_struct *data) {
    (void)cls;
    (void)ntp;
    if (!data || !data->data || data->data_len <= 0) {
        return;
    }
    send_packet(
        XYAP_TYPE_AUDIO_PACKET,
        data->ct,
        data->seqnum,
        data->ntp_time_remote,
        data->rtp_time,
        data->data,
        (uint32_t)data->data_len
    );
}

static void cb_audio_get_format(
    void *cls,
    unsigned char *ct,
    unsigned short *spf,
    bool *usingScreen,
    bool *isMedia,
    uint64_t *audioFormat
) {
    (void)cls;
    char json[256];
    snprintf(
        json,
        sizeof(json),
        "{\"event\":\"audio_format\",\"ct\":%u,\"spf\":%u,\"usingScreen\":%s,\"isMedia\":%s,\"audioFormat\":%llu}",
        ct ? (unsigned int)*ct : 0U,
        spf ? (unsigned int)*spf : 0U,
        (usingScreen && *usingScreen) ? "true" : "false",
        (isMedia && *isMedia) ? "true" : "false",
        audioFormat ? (unsigned long long)*audioFormat : 0ULL
    );
    send_event_json(json);
}

static void cb_video_report_size(void *cls, float *width_source, float *height_source, float *width, float *height) {
    (void)cls;
    char json[256];
    snprintf(
        json,
        sizeof(json),
        "{\"event\":\"video_size\",\"sourceWidth\":%.0f,\"sourceHeight\":%.0f,\"width\":%.0f,\"height\":%.0f}",
        width_source ? *width_source : 0.0f,
        height_source ? *height_source : 0.0f,
        width ? *width : 0.0f,
        height ? *height : 0.0f
    );
    send_event_json(json);
}

static double cb_audio_set_client_volume(void *cls) {
    (void)cls;
    return 0.0;
}

static void cb_audio_set_volume(void *cls, float volume) {
    (void)cls;
    uint32_t bits = 0;
    memcpy(&bits, &volume, sizeof(bits));
    uint8_t payload[4];
    put_u32_le(payload, bits);
    send_packet(XYAP_TYPE_VOLUME, 0, 0, 0, 0, payload, 4);
}

static void cb_audio_flush(void *cls) {
    (void)cls;
    send_packet(XYAP_TYPE_AUDIO_FLUSH, 0, 0, 0, 0, NULL, 0);
}

static void cb_video_flush(void *cls) {
    (void)cls;
    send_packet(XYAP_TYPE_VIDEO_FLUSH, 0, 0, 0, 0, NULL, 0);
}

static void cb_video_pause(void *cls) {
    (void)cls;
}

static void cb_video_resume(void *cls) {
    (void)cls;
}

static int cb_video_set_codec(void *cls, video_codec_t codec) {
    (void)cls;
    if (codec == VIDEO_CODEC_H264 || codec == VIDEO_CODEC_H265) {
        return 0;
    }
    return -1;
}

static void cb_mirror_video_running(void *cls, bool is_running) {
    (void)cls;
    (void)is_running;
}

static bool parse_mac_address(const char *str, unsigned char out[6]) {
    unsigned int b[6];
    if (!str || sscanf(str, "%x:%x:%x:%x:%x:%x", &b[0], &b[1], &b[2], &b[3], &b[4], &b[5]) != 6) {
        return false;
    }
    for (int i = 0; i < 6; ++i) {
        if (b[i] > 0xFFU) return false;
        out[i] = (unsigned char)b[i];
    }
    return true;
}

static int connect_unix_socket(const char *socket_path) {
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) {
        perror("socket(AF_UNIX)");
        return -1;
    }

    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
    int sndbuf = 2 * 1024 * 1024;
    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &sndbuf, sizeof(sndbuf));
    struct timeval snd_timeout;
    snd_timeout.tv_sec = 3;
    snd_timeout.tv_usec = 0;
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &snd_timeout, sizeof(snd_timeout));

    struct sockaddr_un addr;
    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    if (strlen(socket_path) >= sizeof(addr.sun_path)) {
        fprintf(stderr, "Socket path too long: %s\n", socket_path);
        close(fd);
        return -1;
    }
    strncpy(addr.sun_path, socket_path, sizeof(addr.sun_path) - 1);

    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
        perror("connect(AF_UNIX)");
        close(fd);
        return -1;
    }
    return fd;
}

int main(int argc, char **argv) {
    const char *receiver_name = "小芽学习屏";
    const char *device_id = "02:58:49:41:4F:59";
    const char *socket_path = NULL;
    const char *keyfile = "";
    int width = 1920;
    int height = 1080;
    int refresh_rate = 60;
    int max_fps = 60;
    bool enable_h265 = false;

    for (int i = 1; i < argc; ++i) {
        if (strcmp(argv[i], "--name") == 0 && i + 1 < argc) {
            receiver_name = argv[++i];
        } else if (strcmp(argv[i], "--device-id") == 0 && i + 1 < argc) {
            device_id = argv[++i];
        } else if (strcmp(argv[i], "--socket") == 0 && i + 1 < argc) {
            socket_path = argv[++i];
        } else if (strcmp(argv[i], "--keyfile") == 0 && i + 1 < argc) {
            keyfile = argv[++i];
        } else if (strcmp(argv[i], "--width") == 0 && i + 1 < argc) {
            width = atoi(argv[++i]);
        } else if (strcmp(argv[i], "--height") == 0 && i + 1 < argc) {
            height = atoi(argv[++i]);
        } else if (strcmp(argv[i], "--fps") == 0 && i + 1 < argc) {
            max_fps = atoi(argv[++i]);
            refresh_rate = max_fps;
        } else if (strcmp(argv[i], "--h265") == 0) {
            enable_h265 = true;
        } else if (strcmp(argv[i], "--debug") == 0) {
            g_debug_log = true;
        } else if (strcmp(argv[i], "--version") == 0) {
            printf("XiaoyaAirPlayHelper 2.0 (libairplay native)\n");
            return 0;
        }
    }

    if (!socket_path || socket_path[0] == '\0') {
        fprintf(stderr, "Usage: XiaoyaAirPlayHelper --socket <unix-socket> [--name <name>] [--device-id <mac>]\n");
        return 2;
    }

    unsigned char hw_addr[6];
    if (!parse_mac_address(device_id, hw_addr)) {
        fprintf(stderr, "Invalid --device-id MAC address: %s\n", device_id);
        return 2;
    }

    umask(0077);
    signal(SIGPIPE, SIG_IGN);
    signal(SIGTERM, handle_signal);
    signal(SIGINT, handle_signal);

    g_sock_fd = connect_unix_socket(socket_path);
    if (g_sock_fd < 0) {
        return 3;
    }

    int dnssd_error = 0;
    dnssd_t *dnssd = dnssd_init(receiver_name, (int)strlen(receiver_name), (const char *)hw_addr, 6, &dnssd_error, 0);
    if (!dnssd || dnssd_error != 0) {
        fprintf(stderr, "dnssd_init failed: %d\n", dnssd_error);
        close(g_sock_fd);
        return 4;
    }

    /* Configure AirPlay 2 screen-mirroring + audio feature flags (matching UxPlay defaults) */
    dnssd_set_airplay_features(dnssd, 0, 0);   /* HLS video off */
    dnssd_set_airplay_features(dnssd, 1, 1);   /* photo */
    dnssd_set_airplay_features(dnssd, 2, 1);   /* FairPlay DRM */
    dnssd_set_airplay_features(dnssd, 3, 0);
    dnssd_set_airplay_features(dnssd, 4, 0);   /* HLS off */
    dnssd_set_airplay_features(dnssd, 5, 1);
    dnssd_set_airplay_features(dnssd, 6, 1);
    dnssd_set_airplay_features(dnssd, 7, 1);   /* screen mirroring */
    dnssd_set_airplay_features(dnssd, 8, 0);
    dnssd_set_airplay_features(dnssd, 9, 1);   /* audio */
    dnssd_set_airplay_features(dnssd, 10, 1);
    dnssd_set_airplay_features(dnssd, 11, 1);  /* audio packet redundancy */
    dnssd_set_airplay_features(dnssd, 12, 1);  /* FairPlay secure auth */
    dnssd_set_airplay_features(dnssd, 13, 1);
    dnssd_set_airplay_features(dnssd, 14, 1);
    dnssd_set_airplay_features(dnssd, 15, 1);
    dnssd_set_airplay_features(dnssd, 16, 1);
    dnssd_set_airplay_features(dnssd, 17, 1);
    dnssd_set_airplay_features(dnssd, 18, 1);
    dnssd_set_airplay_features(dnssd, 19, 1);
    dnssd_set_airplay_features(dnssd, 20, 1);
    dnssd_set_airplay_features(dnssd, 21, 1);
    dnssd_set_airplay_features(dnssd, 22, 1);
    dnssd_set_airplay_features(dnssd, 23, 0);
    dnssd_set_airplay_features(dnssd, 24, 0);
    dnssd_set_airplay_features(dnssd, 25, 1);
    dnssd_set_airplay_features(dnssd, 26, 0);
    dnssd_set_airplay_features(dnssd, 27, 0);  /* AirPlay2 pairing mode */
    dnssd_set_airplay_features(dnssd, 28, 1);
    dnssd_set_airplay_features(dnssd, 29, 0);
    dnssd_set_airplay_features(dnssd, 30, 1);  /* RAOP support */
    dnssd_set_airplay_features(dnssd, 31, 0);
    dnssd_set_airplay_features(dnssd, 42, enable_h265 ? 1 : 0); /* H.265 multi-codec */

    raop_callbacks_t cbs;
    memset(&cbs, 0, sizeof(cbs));
    cbs.conn_init = cb_conn_init;
    cbs.conn_destroy = cb_conn_destroy;
    cbs.conn_feedback = cb_conn_feedback;
    cbs.conn_reset = cb_conn_reset;
    cbs.video_reset = cb_video_reset;
    cbs.report_client_request = cb_report_client_request;
    cbs.video_process = cb_video_process;
    cbs.audio_process = cb_audio_process;
    cbs.audio_get_format = cb_audio_get_format;
    cbs.video_report_size = cb_video_report_size;
    cbs.audio_set_client_volume = cb_audio_set_client_volume;
    cbs.audio_set_volume = cb_audio_set_volume;
    cbs.audio_flush = cb_audio_flush;
    cbs.video_flush = cb_video_flush;
    cbs.video_pause = cb_video_pause;
    cbs.video_resume = cb_video_resume;
    cbs.video_set_codec = cb_video_set_codec;
    cbs.mirror_video_running = cb_mirror_video_running;

    raop_t *raop = raop_init(&cbs);
    if (!raop) {
        fprintf(stderr, "raop_init failed\n");
        dnssd_destroy(dnssd);
        close(g_sock_fd);
        return 5;
    }

    raop_set_log_callback(raop, raop_log_cb, NULL);
    raop_set_log_level(raop, g_debug_log ? LOGGER_DEBUG : LOGGER_INFO);

    if (raop_init2(raop, 1 /* nohold */, device_id, keyfile) != 0) {
        fprintf(stderr, "raop_init2 failed\n");
        raop_destroy(raop);
        dnssd_destroy(dnssd);
        close(g_sock_fd);
        return 6;
    }

    if (width > 0) raop_set_plist(raop, "width", width);
    if (height > 0) raop_set_plist(raop, "height", height);
    if (refresh_rate > 0) raop_set_plist(raop, "refreshRate", refresh_rate);
    if (max_fps > 0) raop_set_plist(raop, "maxFPS", max_fps);
    raop_set_plist(raop, "overscanned", 0);

    unsigned short tcp_ports[3] = {0, 0, 0};
    unsigned short udp_ports[3] = {0, 0, 0};
    raop_set_tcp_ports(raop, tcp_ports);
    raop_set_udp_ports(raop, udp_ports);

    unsigned short raop_port = raop_get_port(raop);
    if (raop_start_httpd(raop, &raop_port) != 1) {
        fprintf(stderr, "raop_start_httpd failed\n");
        raop_destroy(raop);
        dnssd_destroy(dnssd);
        close(g_sock_fd);
        return 7;
    }
    raop_set_port(raop, raop_port);
    raop_set_dnssd(raop, dnssd);

    dnssd_error = dnssd_register_raop(dnssd, raop_port);
    if (dnssd_error != 0) {
        fprintf(stderr, "dnssd_register_raop failed: %d\n", dnssd_error);
        raop_stop_httpd(raop);
        raop_destroy(raop);
        dnssd_destroy(dnssd);
        close(g_sock_fd);
        return 8;
    }
    dnssd_error = dnssd_register_airplay(dnssd, raop_port);
    if (dnssd_error != 0) {
        fprintf(stderr, "dnssd_register_airplay failed: %d\n", dnssd_error);
        dnssd_unregister_raop(dnssd);
        raop_stop_httpd(raop);
        raop_destroy(raop);
        dnssd_destroy(dnssd);
        close(g_sock_fd);
        return 9;
    }

    char esc_receiver[256];
    json_escape(receiver_name, esc_receiver, sizeof(esc_receiver));
    char listening_json[384];
    snprintf(
        listening_json,
        sizeof(listening_json),
        "{\"event\":\"listening\",\"name\":\"%s\",\"port\":%u}",
        esc_receiver,
        (unsigned int)raop_port
    );
    send_event_json(listening_json);

    /* Main wait loop: watch parent socket for EOF/HUP and signals */
    while (!atomic_load(&g_stop)) {
        if (atomic_exchange(&g_reset_httpd, 0)) {
            raop_stop_httpd(raop);
            unsigned short port = raop_port;
            if (raop_start_httpd(raop, &port) == 1 && port == raop_port) {
                raop_set_port(raop, port);
            } else {
                fprintf(stderr, "raop_start_httpd failed on reset (expected port %u, got %u)\n",
                        (unsigned int)raop_port, (unsigned int)port);
                break;
            }
        }

        struct pollfd pfd;
        pfd.fd = g_sock_fd;
        pfd.events = POLLIN | POLLHUP;
        pfd.revents = 0;

        int pr = poll(&pfd, 1, 250);
        if (pr > 0) {
            if (pfd.revents & (POLLHUP | POLLERR | POLLNVAL)) {
                break;
            }
            if (pfd.revents & POLLIN) {
                uint8_t sink[64];
                ssize_t n = read(g_sock_fd, sink, sizeof(sink));
                if (n <= 0) {
                    break; /* Parent closed socket -> exit cleanly */
                }
            }
        }
    }

    dnssd_unregister_airplay(dnssd);
    dnssd_unregister_raop(dnssd);
    raop_stop_httpd(raop);
    raop_destroy(raop);
    dnssd_destroy(dnssd);

    pthread_mutex_lock(&g_sock_mutex);
    if (g_sock_fd >= 0) {
        close(g_sock_fd);
        g_sock_fd = -1;
    }
    pthread_mutex_unlock(&g_sock_mutex);
    return 0;
}
