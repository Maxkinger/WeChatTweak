# WeChatTweak

[![README](https://img.shields.io/badge/GitHub-black?logo=github&logoColor=white)](https://github.com/sunnyyoung/WeChatTweak)
[![README](https://img.shields.io/badge/Telegram-black?logo=telegram&logoColor=white)](https://t.me/wechattweak)
[![README](https://img.shields.io/badge/FAQ-black?logo=googledocs&logoColor=white)](https://github.com/sunnyyoung/WeChatTweak/wiki/FAQ)

A command-line tool for tweaking WeChat.

## 功能

- 阻止消息撤回
- 阻止自动更新
- 客户端多开

## 安装&使用

```bash
# 安装
brew install sunnyyoung/tap/wechattweak

# 更新
brew upgrade wechattweak

# 执行 Patch
wechattweak patch

# 查看所有支持的 WeChat 版本
wechattweak versions
```

### 微信 4.2.1.12（构建号 270604）

此版本的补丁针对 Apple 芯片（arm64），支持防撤回和禁用自动更新。请从本 fork 包含 270604 配置的分支构建；上面的 Homebrew 命令安装的是原仓库版本。

```bash
swift build -c release
./.build/release/wechattweak versions --config "$PWD/config.json"
# 确认 Current version 为 270604 后，先完全退出微信并备份 WeChat.app：
ditto /Applications/WeChat.app "$HOME/Desktop/WeChat-270604-backup.app"
sudo ./.build/release/wechattweak patch --config "$PWD/config.json"
codesign --verify --deep --strict /Applications/WeChat.app
codesign --verify /Applications/WeChat.app/Contents/Resources/wechat.dylib
open /Applications/WeChat.app
```

请重新构建后再执行补丁。旧版工具只重签应用，未重签已修改的 `wechat.dylib`，且保留了 hardened runtime；这两处都可能导致微信启动时被 macOS 拒绝。`codesign --verify` 只能检查磁盘上的签名，执行 `open` 后还应确认微信窗口正常出现。

微信 4.2.1 的多开使用独立应用副本。每个副本有自己的应用标识和数据容器，不需要对微信的单实例检查打补丁：

```bash
sudo ./.build/release/wechattweak clone --number 2
codesign --verify --deep --strict /Applications/WeChat2.app
open /Applications/WeChat2.app
```

`--number` 可选 2 到 9；创建更多副本时改用尚未占用的编号。副本从当前的 `WeChat.app` 复制，因此若希望副本也有防撤回效果，应先执行 `patch`。微信更新后需要重新适配补丁并重建副本。

在已挂载的官方 270604 安装包上运行签名回归检查：

```bash
WECHAT_270604_SOURCE="/Volumes/WeChat/WeChat.app" bash Tests/signing-270604.sh
WECHAT_270604_SOURCE="/Volumes/WeChat/WeChat.app" bash Tests/clone-signing-270604.sh
```

根据实际挂载点调整路径。两个脚本只修改临时副本。

## 参考

- [微信 macOS 客户端无限多开功能实践](https://blog.sunnyyoung.net/wei-xin-macos-ke-hu-duan-wu-xian-duo-kai-gong-neng-shi-jian/)
- [微信 macOS 客户端拦截撤回功能实践](https://blog.sunnyyoung.net/wei-xin-macos-ke-hu-duan-lan-jie-che-hui-gong-neng-shi-jian/)
- [让微信 macOS 客户端支持 Alfred](https://blog.sunnyyoung.net/rang-wei-xin-macos-ke-hu-duan-zhi-chi-alfred/)

## 贡献者

This project exists thanks to all the people who contribute.

[![Contributors](https://contrib.rocks/image?repo=sunnyyoung/WeChatTweak)](https://github.com/sunnyyoung/WeChatTweak/graphs/contributors)

## License

The [AGPL-3.0](LICENSE).
