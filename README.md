# Komikku HarmonyOS

原生 HarmonyOS NEXT / ArkTS 漫画阅读器，由 Android 版 Komikku 迁移而来。支持手机与平板，具备本地书库、在线阅读、章节下载、规则导入与阅读器手势。

> **本应用不内置、不提供、不推荐任何漫画图源或内容。** 首次启动显示免责声明；图源必须由用户自行导入。应用不附带任何站点规则、默认漫画、封面或书库。

## 项目来源与关系

本项目是 [Komikku](https://github.com/komikku-app/komikku) 的 HarmonyOS 原生移植版本。原项目由 Javier Tomás 等人开发，以 Apache License 2.0 授权（Copyright 2015 Javier Tomás）。

本项目将 Android 版（Kotlin / Jetpack Compose）**完整重写**为 HarmonyOS NEXT 原生应用（ArkTS / ArkUI），代码不与原项目共用，且功能边界有所调整：不内置任何图源、不提供外部服务与 OAuth、规则引擎限定为纯声明式 JSON 解析。因此：

- 本项目是独立的移植实现，**不是原项目的官方分支**，也不与原仓库同步更新；
- 原项目上游的 issue、Pull Request 与版本发布均不适用于本项目；
- 反馈问题或提出需求请在本仓库进行，不要提交到原项目。

## 免责声明

Komikku HarmonyOS 只提供漫画阅读、文件管理、本地书库与声明式规则解析能力。应用本身不提供、不内置、不推荐任何漫画图源或漫画内容，也不对第三方内容的合法性、准确性或可用性负责。

你自行添加的图源、规则、下载内容，请确保已获得合法授权，并遵守所在地区法律法规。使用第三方图源产生的风险与责任由使用者自行承担。

## 功能

- **书架 / 历史 / 浏览 / 更多** 四个页面，手机使用底部导航，平板使用侧边导航。
- **浏览**：默认显示所有已导入图源的列表（首字纯色方形图标 + 名称）；点击图源进入内容页，自动加载热门，支持最新、搜索、加载更多与保存搜索。
- **图源管理**（更多 > 图源管理）：集中管理已导入图源（启用 / 停用 / 删除）与全部导入入口（远程 URL、本地规则文件、粘贴 JSON、批量图库 URL、CBZ/ZIP、本地目录）。
- **空状态**：任意页面没有内容时统一显示“此处空空如也”。
- **声明式规则引擎**：支持 JSON 字段路径规则和 HTML 正则规则，不包含可执行插件。
- **图源导入**：远程规则 URL、本地规则文件、粘贴 JSON、批量外部图库 URL。
- **本地漫画**：导入 CBZ/ZIP 或图片文件夹。
- **在线阅读**：热门、最新、搜索、详情、章节列表、分页图片。
- **阅读器**：沉浸模式、三分区点击、左右翻页动画、上下无缝滚动、双指缩放、末页自动下一章。
- **离线能力**：章节下载、仅下载内容、无痕模式、Wi-Fi 限制、后台更新调度。
- **书库管理**：收藏、分类、保存搜索、更新检查、阅读历史。
- **备份恢复**：将书库与规则导出为本地备份文件，并可从备份恢复。
- **动态域名**：规则可声明入口页、发布页、备用域名与 TTL；请求失败或返回空列表时自动切换域名。

## 环境要求

- DevEco Studio 6.1.1.300 或兼容版本。
- HarmonyOS SDK `6.1.1(24)`。
- HarmonyOS NEXT 真机或模拟器，支持手机 / 平板。
- 真机调试需要在 DevEco 中登录开发者账号并完成签名；上架包通过 DevEco / AGC 流程处理。

工程配置：

- 包名：`app.komikku.hmos`
- 模块：`entry`
- 设备类型：`phone`、`tablet`
- 权限：仅 `INTERNET` 与 `GET_NETWORK_INFO`

## 克隆与运行

```bash
git clone <你的仓库地址>
cd komikku
ohpm install
```

用 DevEco Studio 打开项目根目录，等待依赖与 SDK 同步完成：

- 本地调试：选择 `debug`，连接真机或模拟器后运行 `entry`。
- 上架构建：选择 `release`，执行 `Build > Build Hap(s)/APP(s) > Build APP(s)`。

命令行构建（在项目根目录，使用 DevEco 自带 `hvigorw`）：

```bash
export DEVECO_SDK_HOME="D:/DevEco Studio/sdk"

# debug HAP
hvigorw assembleHap --mode module -p module=entry -p product=default --no-daemon

# release APP
hvigorw assembleApp --mode project -p product=default -p buildMode=release --no-daemon
```

产物：

- `entry/build/default/outputs/default/entry-default-unsigned.hap`
- `build/outputs/default/komikku-default-unsigned.app`

未签名产物适用于本地构建验证；应用市场上架请使用 DevEco 登录上传流程，由 DevEco / AGC 完成签名。不要将未签名 `.app` 直接从网页上传。

## 首次使用

1. 首次启动阅读并确认免责声明。
2. 进入 **更多 > 图源管理**，在“导入外部画廊 / 图源 / 插件”区域选择：
   - **导入 URL**：填写远程规则仓库或单个 JSON 规则地址。
   - **本地规则文件**：从系统文件选择器选择 JSON 文件。
   - **导入粘贴规则**：直接粘贴规则 JSON。
   - **批量图库 URL**：每行一个外部图库或图片 URL。
   - **CBZ/ZIP 导入**、**本地文件夹**：导入本地漫画。
3. 进入 **浏览** 页，在图源列表中选择刚导入的图源，进入内容页后使用热门、最新或搜索浏览。
4. 打开漫画并收藏后，可在书架和历史页继续阅读。

如果图源列表为空，这是正常状态：项目中没有任何内置图源。

## 规则格式

导入内容支持以下形式：

- 单个规则对象；
- 规则数组；
- 包含 `sources` / `rules` / `plugins` 数组的对象；
- 远程索引对象中的 `entries[].url` 会被逐个下载并导入。

规则必须是**纯 JSON 数据**。包含可执行代码、脚本、反射或插件加载字段的规则会被拒绝。

下面是一个**仅用于说明字段结构**的示例，`example.invalid` 是不可解析域名，不是可用图源：

```json
{
  "id": "my-rule",
  "name": "我的规则",
  "lang": "zh",
  "version": 1,
  "baseUrl": "https://example.invalid",
  "kind": "json",
  "supportsLatest": true,
  "isNsfw": false,
  "headers": {},
  "endpoints": {
    "popular": "{baseUrl}/popular?page={page}",
    "latest": "{baseUrl}/latest?page={page}",
    "search": "{baseUrl}/search?q={query}&page={page}",
    "details": "{mangaUrlRaw}",
    "chapters": "{mangaUrlRaw}",
    "pages": "{chapterUrlRaw}"
  },
  "json": {
    "listPath": "data",
    "detailsPath": "data",
    "chaptersPath": "data.chapters",
    "pagesPath": "data.pages",
    "fields": {
      "title": "title",
      "url": "url",
      "cover": "cover",
      "author": "author",
      "artist": "artist",
      "description": "description",
      "genre": "genre",
      "status": "status",
      "chapterName": "name",
      "chapterUrl": "url",
      "chapterNumber": "number",
      "chapterDate": "date",
      "pageUrl": "url"
    }
  }
}
```

可用 URL 占位符：

- `{baseUrl}`：当前规则域名。
- `{query}`：URL 编码后的搜索词。
- `{page}`：页码。
- `{mangaUrlRaw}`、`{chapterUrlRaw}`：原始详情 / 章节地址。
- `{mangaUrl}`、`{chapterUrl}`：编码后的详情 / 章节地址。

`kind` 可填 `json` 或 `html`。HTML 规则使用 `html.itemPattern`、`html.patterns`，并可通过 `html.profiles` 为 `list`、`details`、`chapters`、`pages` 分别定义解析配置。

可选扩展字段：

- `dynamicDomain`：动态域名入口、发布页、备用域名和缓存时间。
- `imageDecode`：图片后处理配置。
- `searchById`：数字编号等直达详情的匹配规则。
- `searchFallbackQuery`：搜索词为空时使用的默认关键词。

## 隐私与数据

- 数据保存在应用沙箱内，包括首选项、数据库、下载与临时图片目录。
- 应用不提供账号、云同步、统计、广告或第三方追踪服务。
- 只有当你主动使用导入的图源或规则时，应用才会访问对应网络地址。
- 备份文件由用户在“更多”页主动导出和恢复；应用不会自动上传备份。
- 本地图片通过系统文件 URI 显示，避免沙箱绝对路径导致的黑屏。

## 目录结构

```text
AppScope/                         应用级配置与名称
entry/src/main/ets/
  pages/Index.ets                 全部页面与阅读器
  services/AppServices.ets        服务容器与启动流程
  services/TaskScheduler.ets      后台更新调度
  data/                           数据库与首选项
  model/Models.ets                数据模型
  sources/                        规则引擎、导入器、域名解析、图片处理
  net/HttpClient.ets              原生 HTTP
entry/src/main/resources/         资源与页面配置
entry/obfuscation-rules.txt       规则字段兼容所需混淆约束
```

## 常见问题

**为什么没有任何图源？**  
这是设计行为。应用不附带图源，请在「更多 > 图源管理」自行导入规则。

**更新后还能看到旧图源？**  
升级版本会自动清除旧版自动导入的内置图源。若要完全干净测试，请卸载应用并清除数据后重新安装。

**网络错误 2300999 或请求失败？**  
通常是图源域名变化、TLS/CDN 拦截或规则失效。请换用支持动态域名的规则，或稍后重试。

**在线图片或本地图片黑屏？**  
先确认规则页面地址是否正确；本地图片由应用转换为文件 URI 显示，若仍异常可重新导入章节或本地漫画。

**release 包提示未签名？**  
本地构建产物未签名属于正常情况。上架时使用 DevEco 登录账号上传，按 DevEco / AGC 提示完成签名与发布。

## 贡献

欢迎提交 Bug 修复、ArkUI 适配、规则引擎兼容性改进和文档修正。提交前请注意：

- 不要提交任何具体图源、站点规则、默认漫画或成人内容。
- 不要恢复外部服务、OAuth 或可执行插件机制。
- 保持规则引擎为纯声明式 JSON 解析。
- 至少验证 debug 构建；涉及资源、权限或打包逻辑时验证 release APP。
- 修改边界或架构时同步更新 `AGENT.md`。

## 许可证

本项目沿用原项目的 **Apache License 2.0** 授权，仓库根目录附有完整的 `LICENSE` 文件。

```text
Copyright 2015 Javier Tomás

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
```

移植与 HarmonyOS 原生部分的版权归本项目贡献者所有，同样按 Apache-2.0 提供。本项目为独立重写，非原项目官方分支；原项目的版权与商标归其各自所有者所有。
