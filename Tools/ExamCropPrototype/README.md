# 试卷逐题切图

独立的 macOS 试卷切图组件。选择一张试卷照片后，自动标出大题。拖动框内可移动，拖动两个角可调整大小。橙色框表示建议复核。导出会为每道题生成一张 PNG。

组件面向题号顺序递增的单栏或双栏试卷。左栏题目续到右栏时，组件会尝试关联两个题框，并提示复核。两个框可以独立调整。导出时按原图像素裁切，再按阅读顺序从上到下拼成一张题图。遇到续题漏识别，可以选中题目后手动添加续题框。

```sh
swift run --package-path Tools/ExamCropPrototype
swift run --package-path Tools/ExamCropPrototype ExamCropPrototype --scan image.jpg output-directory
```

小芽学习的原生桌面通过「学习工具 → 试卷逐题切图」打开随包附带的 `XiaoyaExamCrop.app`。组件有独立窗口和沙盒，文件仅由系统选择器授予访问权限。小芽桌面只请求打开组件，组件缺失或启动失败会在桌面显示提示。学习模式下组件关闭后返回小芽桌面。

组件自身通过 `ExamCropKit` 使用 `ExamCropView`。只需要自动定位和裁切的调用方可使用 `ExamCropDetector.scan(_:)` 与 `ExamCropPage`。
