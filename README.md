# F30B Pro 短信增强（esms）

给中兴 **F30B Pro（UF22，`ZTE_F30B_Pro`）** 补上网页收发短信的能力。

这类随身 WiFi 的固件（`ZTE_F30B_Pro_B8G_1C030X_T3_D8003`）里没有 `zte_isms`，后台既没有短信入口，原厂那个 `SEND_SMS` 接口也只会返回 `success` 而短信根本发不出去，`sms_data_total` 永远是空的。这个项目绕开固件那套假接口，直接走设备自带的 AT 通道：一个后台守护脚本每 5 秒轮询一次 `AT+CMGL=4` 把短信落成文件，网页读文件显示；发送则把内容编成 PDU 丢进 `/cgi-bin/tw_upload/smsout`，守护认标记提交给模组。

装完只多一个页面，**原厂后台一个字不动**。

```
http://192.168.0.1/esms.html
```

---

## 支持情况

| 项目 | 状态 |
| --- | --- |
| 中兴 F30B Pro（UF22） | ✅ 实测通过 |
| 移动卡 | ✅ 收发正常 |
| 联通卡 | ✅ 收发正常 |
| 电信卡 | ❌ 只能上网，发不出也收不到 |
| 有 `zte_isms` 的完整固件 | 用原厂短信即可，不需要本项目 |

电信卡不是配置问题。`AT+CEER` 会明确回 `CS Mobility Management, Combined EPS attach or TAU successful for EPS only, CS domain not available`——只有 EPS 没有 CS 域，短信这条路在硬件侧就是断的，别再折腾了。

---

## 前置条件

- Windows（自带 PowerShell 就行，装了 PowerShell 7 也可以）
- `platform-tools` 里的 **adb.exe**，放到本目录或上一层的 `tools\` 里，或者已经在 PATH 里
- 设备能 `adb devices` 看到，并且 `adb shell id` 是 `uid=0`

> 设备固件的 shell 是精简 busybox，`adb root` 是没用的，这条路走的是固件自带的 root 权限。

---

## 安装

**双击 `一键部署.bat`** 就行。它会自动找 adb、推文件、重挂分区、重启守护，最后逐个比对哈希。

窗口停在 `部署完成，打开 http://192.168.0.1/esms.html 即可使用。` 就成功了。

命令行里也一样：

```powershell
.\一键部署.bat
```

或者直接调脚本（参数更全）：

```powershell
cd tools
pwsh -NoProfile -File .\deploy.ps1                    # 部署 / 更新
pwsh -NoProfile -File .\deploy.ps1 -Action status     # 巡检
pwsh -NoProfile -File .\deploy.ps1 -Action restart    # 只重启守护
pwsh -NoProfile -File .\deploy.ps1 -Action uninstall -ConfirmUninstall   # 卸载
```

部署完成后打开 `http://192.168.0.1/esms.html`，手机浏览器也能用（页面是按 683 宽的设备屏做的）。

---

## 它装了什么

只有一个新增页面和它的依赖，5 个文件：

| 文件 | 落到设备 | 作用 |
| --- | --- | --- |
| `deploy/web/esms.html` | `/etc_ro/web/esms.html` | 页面骨架 |
| `deploy/web/esms.css` | `/etc_ro/web/assets/esms.css` | 样式 |
| `deploy/web/esms.js` | `/etc_ro/web/assets/esms.js` | 交互与轮询 |
| `deploy/web/sms.js` | `/etc_ro/web/assets/sms.js` | PDU 编解码 |
| `deploy/zwweb/smsd.sh` | `/etc_ro/zwweb/smsd.sh`（755） | 后台守护 |

不覆盖原厂的 `index.html`、`stock.html`、`f30.js`，所以出问题直接把页面删掉就干净回退。

运行时数据都在 `/tmp`，重启即清空：`sms_raw.txt`（收件箱原始 PDU）、`sms_meta.txt`（短信中心号码、条数、时间戳）、`sms_send_result.txt`（发送结果）。

---

## 三个关键设置（自己改代码时必须保留）

1. **`AT+CNMI=2,1,0,0,0`** — 第四位 `<mt>` 必须是 `1`。出厂是 `2`，表示新短信直接推给串口、不写存储；本项目是轮询而不是常驻监听串口，推过来没人接就丢了。现象是"手机发了好几条，设备一条没有"。守护启动时设一次，之后每 24 轮（约 2 分钟）再设一次。

2. **`AT+CMGF=0`** — 必须 PDU 模式，文本模式在这块模组上不可靠。

3. **发送是两段式** — 先 `AT+CMGS=<TP长度>` 等 `>` 提示，再把 PDU 加 `\x1A` 提交。中间不能并发执行别的 `at` 命令，否则输出会交织写坏；守护靠 `killall at` 之后再提交来保证这一点。

另外，设备上**只能有一个 `smsd.sh` 实例**。多开的话它们各每 5 秒抢一次串口，AT 输出会被写坏，重挂只读也会失败。

---

## 常见问题

**页面打得开，但看不到短信、发送提示失败**
守护进程没了。`tools\deploy.ps1 -Action status` 看 `pid=`，是空的就 `-Action restart`。根因通常是启动方式不对——`( /bin/sh smsd.sh & )` 后面必须再跟点命令、回读 PID，否则 adb 会话一断，进程就被回收了。

**手机发过来的短信设备收不到**
就是上面第 1 条 `<mt>` 的问题。`AT+CNMI?` 看第四位是不是 `1`。

**`部署` 报 `FAIL` 但设备上文件其实变了**
md5 对不上说明写进去的不是本地这份。常见于根分区还在 rw 状态导致的写缓存问题，重跑一次部署即可；连续失败就手动 `mount -o remount,ro /` 确认恢复只读。

**`adb devices` 显示 `unauthorized`**
设备屏幕上可能会弹授权框，接受不到的话换根线或者先 `adb kill-server` 再连。

**装完页面是旧的**
前端静态资源带 `?v=` 参数，改了 `esms.js` 记得同步改 `esms.html` 里的版本号，否则浏览器吃缓存。

**电信卡**
见上面"支持情况"，别试了。

---

## 卸载

```powershell
cd tools
pwsh -NoProfile -File .\deploy.ps1 -Action uninstall -ConfirmUninstall
```

删掉那 5 个文件、停掉守护、把分区挂回只读。因为是纯新增，设备会完全回到原厂状态。

手动卸也行：`kill` 掉 `smsd.sh`，然后 `rm` 掉 `/etc_ro/web/esms.html`、`/etc_ro/web/assets/esms.{css,js}`、`/etc_ro/web/assets/sms.js`、`/etc_ro/zwweb/smsd.sh`。

---

## 目录

```
.
├─ 一键部署.bat          # 双击安装
├─ .gitattributes        # 锁死 smsd.sh 的 LF 换行
├─ deploy/
│  ├─ web/               # 4 个前端文件
│  └─ zwweb/smsd.sh      # 守护脚本
└─ tools/
   └─ deploy.ps1         # deploy / status / restart / uninstall
```

`.gitattributes` 不是摆设：`smsd.sh` 一旦被 Git 转成 CRLF，推到设备上 `sh` 第一行就报 `syntax error`，因为这是要直接在设备 shell 里跑的脚本，不是给 Windows 用的。

---

## 免责声明

改的是自己设备的只读分区，风险自担。**不要**在设备上执行 `reboot`、`nv set` + `AT+CFUN` 这类操作——后者实测会把模组打进零信号状态，只能彻底断电才能恢复。本项目所有操作都可逆，卸载即还原。