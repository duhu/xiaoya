import { appReady, getAppDocument, saveAppDocument } from "./bridge-sdk.js";

const input = document.querySelector("#note");
const save = document.querySelector("#save");
const status = document.querySelector("#status");
let revision = 0;

try {
  await appReady();
  const snapshot = await getAppDocument();
  input.value = snapshot.document?.note ?? "";
  revision = snapshot.revision;
  input.disabled = false;
  save.disabled = false;
  status.textContent = "已就绪";
} catch (error) {
  status.textContent = error.code === "UNAVAILABLE" ? "请在小芽桌面打开" : "读取失败（" + error.code + "）";
}

save.addEventListener("click", async () => {
  save.disabled = true;
  try {
    const result = await saveAppDocument({ note: input.value }, { expectedRevision: revision });
    revision = result.savedRevision;
    status.textContent = "已保存";
  } catch (error) {
    status.textContent = error.code === "CONFLICT" ? "记录已更新，请重新打开应用" : "保存失败（" + error.code + "）";
  } finally {
    save.disabled = false;
  }
});
