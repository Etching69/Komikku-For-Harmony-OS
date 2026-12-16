# AGENT.md

本文件是给在本仓库中工作的 AI 编码代理、维护者和贡献者的协作约束。优先级顺序：**用户当前明确指令 > 本文件 > README.md**。

## 1. 项目身份

- 项目：Komikku HarmonyOS，原生 HarmonyOS NEXT / Stage 模型 / ArkTS 漫画阅读器。
- 应用包名：`app.komikku.hmos`。
- 当前目标 SDK：`6.1.1(24)`；本机验证环境为 DevEco Studio 6.1.1.300。
- 设备形态：`phone`、`tablet`；手机使用底部导航，平板使用侧边导航。
- 数据全部保存在应用沙箱：首选项、关系型数据库、下载目录。
- 项目不包含后端服务、账号体系、统计上报或云端同步。

## 2. 绝对边界

修改本工程时必须遵守以下边界，除非用户在本轮对话中明确要求改变：

1. **不得内置任何图源、漫画内容、封面、站点域名、规则样例或默认书库。**
   - 不要恢复 `entry/src/main/resources/rawfile/sources.json`。
   - 不要在根目录或 `rawfile` 中新增 `*.rule.json` 或等价规则文件。
   - 不要在数据库初始化、备份样例、测试资源、UI 提示中放具体图源。
   - 文档中的示例必须使用明显不可用的占位域名，并注明“不是内置图源”。
2. **规则只接受纯声明式 JSON。** 不得加载或执行 JavaScript、dex、APK、反射、JNI、动态类或任何可执行插件代码。
3. **不得恢复外部服务、OAuth、账号登录、进度同步或第三方追踪上报。** 网络访问只允许由用户主动导入的规则/图库触发。
4. 不要提交或硬编码证书、密码、密钥、Token、签名材料或备案隐私信息。签名由 DevEco / AGC 流程处理。
5. 不要修改 `bundleName`、目标 SDK、兼容 SDK 或应用身份，除非用户明确要求。
6. 不要擅自执行真机安装、下载安装、AGC 上传、发布或任何对外部系统产生实际影响的操作。

## 3. 架构地图

| 路径 | 职责 |
| --- | --- |
| `entry/src/main/ets/pages/Index.ets` | 全部页面、导航、书架/更新/历史/浏览/更多 UI、阅读器交互 |
| `entry/src/main/ets/services/AppServices.ets` | 单例服务入口；初始化首选项、数据库、任务调度；清理旧内置图源 |
| `entry/src/main/ets/model/Models.ets` | 数据模型与默认空白规则工厂，不包含具体站点规则 |
| `entry/src/main/ets/data/Database.ets` | relationalStore 表结构、CRUD、备份/恢复 |
| `entry/src/main/ets/data/Preferences.ets` | 阅读器与启动相关首选项 |
| `entry/src/main/ets/sources/SourceEngine.ets` | JSON/HTML 声明式规则解析、URL 构造、动态域名与失败换域名 |
| `entry/src/main/ets/sources/PluginImporter.ets` | URL / 文件 / 粘贴规则导入；规则安全检查 |
| `entry/src/main/ets/sources/DomainResolver.ets` | 动态域名探测、TTL 缓存、失效与备用域名 |
| `entry/src/main/ets/sources/ImageDecoder.ets` | 可选图片切块还原与 PNG 打包 |
| `entry/src/main/ets/net/HttpClient.ets` | 原生 HTTP 请求；错误信息带完整 URL |
| `entry/src/main/ets/services/TaskScheduler.ets` | WorkScheduler 后台更新调度 |
| `AppScope/app.json5`、`entry/src/main/module.json5` | 应用身份、权限、Ability、deeplink、设备类型 |

## 4. 编码约定

- 使用 ArkTS 严格语法；避免 `any`、`Record` 字面量无类型推断、不必要的 `as unknown as`。
- 新增模块路径要在 `entry/src/main/resources/base/profile/main_pages.json` 中登记。
- 创建目录前统一使用 `AppServices.ets` 中的 `ensureDirectory()` 思路，避免重复 `mkdirSync` 抛 `File exists`。
- 本地沙箱绝对路径不能直接交给 `Image`；先通过 `fileUri.getUriFromPath()` 转成 URI。
- 属性混淆必须保持关闭。规则字段由字符串路径访问，开启属性混淆会破坏导入、解析和备份恢复。
- 新增用户可见文本时同时检查深色资源与手机/平板布局。
- 修改权限字符串时需要同步检查隐私政策、应用市场审核说明与 README。
- 任何用户数据删除都要有明确 UI 确认；不要在启动流程中静默删除用户导入的图源。升级清理只针对旧版本自动导入的 `origin === 'bundled'` 记录。

## 5. 构建与验证

在 DevEco 中可直接执行 `Build > Build Hap(s)/APP(s) > Build APP(s)`。命令行在项目根目录使用 DevEco 自带 `hvigorw`（本仓库没有 wrapper）：

```bash
export DEVECO_SDK_HOME="D:/DevEco Studio/sdk"

# debug HAP
hvigorw assembleHap --mode module -p module=entry -p product=default --no-daemon

# release APP（上架包）
hvigorw assembleApp --mode project -p product=default -p buildMode=release --no-daemon
```

产物位置：

- HAP：`entry/build/default/outputs/default/entry-default-unsigned.hap`
- APP：`build/outputs/default/komikku-default-unsigned.app`

提交前检查清单：

1. 全工程（排除 `build/`、`oh_modules/`）搜索具体站点名称、域名、规则 ID，确认没有内置图源残留。
2. 确认 `entry/src/main/resources/rawfile/` 为空或不存在。
3. 确认 `SourceEngine.assertRule()` 仍禁止可执行内容。
4. 确认 `AppServices.open()` 不再加载内置规则。
5. 执行 release 构建；构建成功后解包 APP/HAP，确认最终产物里没有规则资源或站点字符串。
6. 检查 `.gitignore` 仍忽略 `oh_modules/`、`build/`、`.hvigor/`、`local.properties`。

若本机安全策略阻止构建工具批量清理缓存，只清理对应的 `entry/build/default/cache/...` 子目录后重试，不要绕过安全策略或提交缓存产物。

## 6. 文档与发布

- `README.md` 面向用户：只写功能、构建、导入、隐私与故障排查。
- `AGENT.md` 面向代理：写边界、架构与验证规则。
- 仓库采用 Apache License 2.0，与上游 Komikku 一致，`LICENSE` 位于根目录。不得擅自更换许可证或删除原版权声明（Copyright 2015 Javier Tomás）。
- 本项目是独立重写的 HarmonyOS 移植版，非上游官方分支。文档与代码中不要宣称与上游同步、兼容或由其官方维护。
- 隐私政策、备案号、签名材料、AGC 上传属于发布流程，不要擅自写入代码或文档为“已完成”。
