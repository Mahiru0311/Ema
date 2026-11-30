# Ema 工作约定

Ema 是 Wow-CaiCai/Coda 的 fork（Mahiru0311/Ema，AGPL-3.0），iOS 听歌 App，
只保留酷狗 + 汽水两个平台。内部模块名仍叫 Coda / CodaCore，不要改名。

## 构建与安装

- 本机没有 Swift 工具链，**不本地构建**。构建与测试以 GitHub Actions
  （`.github/workflows/ci.yml`，push 到 `ema-phase0` / `main` 即触发）为准，
  产物为未签名通用 IPA。
- 用户拿到 IPA 后自行签名安装（LCSign / TrollStore 式侧载），不走 App Store。
- 不要往 `/Applications` 部署，不要在真机/模拟器上安装，不要启动应用。

## 测试

- 不要启动真机自动化测试（XCUITest / 测试 Runner / `xcodebuild test`），
  除非用户当次明确要求。用户说“测试交给我”时立即停手，只交付构建。
- 单元测试走 CI 的 `swift test`，不要在本机假装跑过。

## 平台与品牌

- 只做酷狗 + 汽水：不要加回网易云 / QQ 音乐 / 波点，不要新接平台，
  不要发明原项目没有的功能。删掉的功能不要以别的形式复活。
- 品牌保持 Ema / `com.ema.music`（开发版 `.dev` 后缀）；用户可见文案
  不要出现 Coda / 网易云等旧名。
- 保留 AGPL 署名与上游来源说明，不要抹掉原作者 / 原项目的信息。

## 其它

- `ema-phase0` 上的提交与推送是正常工作流（推上去跑 CI 验证）；合入 `main`、打 tag、发 IPA 是 Phase 0 的既定收尾，用户已于 2026-11-30 22:30 授权（「继续做 Phase 0」），CI 与 IPA 同头双绿即可执行，无需再确认。
- 需要设备、账号或真机验证时直接说明，不要猜测结果。
