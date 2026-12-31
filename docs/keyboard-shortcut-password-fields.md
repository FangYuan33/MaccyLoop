# Troubleshooting MaccyLoop shortcuts

[简体中文](../README.md) · [English guide](../README.en.md)

Start in a blank, ordinary text document with a harmless sample. Avoid testing with passwords, verification codes or private clipboard history.

| Symptom | What to check |
|---|---|
| How do I open history? | Hold ⌘V or click the menu bar icon. Change the delay under General → Hold delay. |
| The panel opens but nothing is pasted | Hold for the configured delay (200 ms by default) and release Command on a history row. Search, editing and empty results keep the panel open. |
| Nothing happens when holding ⌘V | Keep Command down and hold any V press for the configured delay. Check recording, storage types, competing shortcuts and the installed build's permission in Privacy & Security. |
| Pressing Return only copies | In a hold-opened panel Return pastes directly. For other entry points, use ⌥ Return or enable automatic paste. |
| Only secure fields behave differently | Secure input can limit global shortcuts. Use the target app’s supported input method or password manager. Leave secure input enabled. |

If another app intercepts ⌘V, change its shortcut or disable the conflicting handler. The menu bar icon remains available without a global shortcut.

## 在密码框中无法使用快捷键

先在普通空白文稿中用虚构文本测试。若只有密码框受影响，安全输入可能限制全局快捷键。请使用目标应用支持的输入方式或密码管理器，保留安全输入保护。

如果普通文稿也受影响，请检查“通用 → 长按延迟”、记录暂停状态和系统授权。打开历史固定使用长按 ⌘V。若快捷键冲突，请检查其他应用的粘贴快捷键，也可以点击菜单栏图标打开面板。
