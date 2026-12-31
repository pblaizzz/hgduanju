# hgduanju

片刻剧场：基于 [openhongguo](https://github.com/beilunyang/openhongguo) 的网页版短剧播放器，使用 Next.js、React 和 TypeScript。

## 本地运行

需要 Node.js 20.9+ 和系统 `curl`。

```sh
npm install
npm run dev
```

打开 [http://127.0.0.1:3100](http://127.0.0.1:3100)。默认读取真实红果片单；右上角可以切换到有明确标记的体验片单。

- [真实片单](http://127.0.0.1:3100/?source=live)
- [体验片单](http://127.0.0.1:3100/?source=demo)

## 已实现

- 首页推荐、内容类型切换、分页加载及重复条目去重。
- 搜索、搜索联想、热搜、短剧榜单。
- 剧集详情、分组选集、正序/倒序、不可播放集的提示。
- 播放、拖动进度、倍速、全屏、清晰度、上一集/下一集、自动连播。
- 当前浏览器的收藏、观看记录、断点续播；续播回退 3 秒。
- 手机、平板及桌面布局，键盘操作和减少动画偏好。
- 对上游 HEIC 封面做 JPEG 转换，避免浏览器不支持而丢失封面。

## 数据与播放

服务端提供片单、封面和播放信息。真实视频由手机或浏览器通过 HTTPS 从片源加载，服务端不下载、缓存或转码视频。支持未加密、音视频合一的兼容视频文件和设备支持的 HLS 流。没有可直放版本时会显示原因。加密内容请在官方平台观看。

默认优先 720p，手动选择的清晰度优先。自动连播开启时，当前集播放到 10 秒后，客户端尝试缓存下一集。跨域限制可能阻止后台预载，届时仍由播放器直接请求片源。HLS 只预取播放信息，由系统播放器处理分段。

- SDK 匿名设备档案保存在本地 `.cache/anonymous.json`，Vercel 环境使用临时目录。请勿提交或分享设备档案。
- 观看记录及收藏保存在当前站点的 `localStorage`，不会跨浏览器或跨设备同步。
- 可复制 `.env.example` 为 `.env.local`，将 `NEXT_PUBLIC_DEFAULT_SOURCE` 设为 `live` 或 `demo`。

## 检查

```sh
npm run typecheck
npm test
npm run build
npm start
```

自动测试使用本地样例和模拟片源，覆盖清晰度选择、直放限制、预载、记录恢复及 API 响应。真实片源可用性取决于授权、网络和设备的媒体支持。

## 素材与项目条款

体验片单的剧名、简介及分集是界面示例；每集播放同一段 **Big Buck Bunny** 预告片（Blender Foundation，CC BY 3.0），文件来自 [W3C 媒体样例](https://media.w3.org/2010/05/bunny/trailer.mp4)，[原作品](https://peach.blender.org/)。体验封面照片来自 Unsplash，来源见 `ASSETS.md`。

上游项目的代码许可证为 Apache 2.0，同时 README 声明学习研究用途及禁止商业使用。视频、封面及元数据仍属于原权利人，公开商业上线前需要厘清项目使用条款与内容授权。
