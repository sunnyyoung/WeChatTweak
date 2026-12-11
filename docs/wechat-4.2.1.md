# WeChat 4.2.1 (270627)

WeChat 4.2 stores its application code in `Contents/Resources/wechat.dylib`.
This implementation builds on [PR #1044](https://github.com/sunnyyoung/WeChatTweak/pull/1044)
by JxWade and adds recall interception and multi-instance support for build
`270627` on both architectures.

| Target | Architecture | Virtual address | Original entry bytes | Replacement |
| --- | --- | --- | --- | --- |
| revoke | arm64 | `0x3df01b8` | `085cc0398800f837` | `00008052c0035fd6` |
| revoke | x86_64 | `0x44cb400` | `0fb607` | `31c0c3` |
| multiInstance | arm64 | `0x217900` | `ff0306d1fc6f14a9` | `20008052c0035fd6` |
| multiInstance | x86_64 | `0x250d00` | `554889e54157` | `b801000000c3` |

The recall predicates compare a C++ string to the nine-byte literal
`revokemsg` and immediately follow the message-type-10000 predicate. This
build compares the literal inline rather than lazily constructing a static
string as described for 4.2.0. The replacements return false.

The multi-instance function entries are confirmed by `LC_FUNCTION_STARTS`.
Both call `runningApplicationsWithBundleIdentifier:`, return true for fewer
than two instances, and activate an existing instance otherwise. Their
replacements return true immediately.

## Signing

Sign the modified dylib explicitly: `codesign --deep` does not descend into
`Contents/Resources`. Deep signing remains necessary to give the launcher
and frameworks matching ad-hoc identities. Preserve sandbox permissions and
application groups so WeChat can access its existing container.

On macOS 27.2, preserving Tencent's `com.apple.application-identifier` and
`com.apple.developer.team-identifier` with an ad-hoc signature causes an
immediate `Taskgated Invalid Signature` termination. Remove these two
identity declarations from the outer app's entitlements and re-sign it;
retain the remaining entitlements.

## Usage

Back up WeChat and quit all instances before patching. From the repository:

```sh
swift build -c release
sudo .build/release/wechattweak patch --config "$PWD/config.json"
open -n /Applications/WeChat.app
```

Pass the local config explicitly until the upstream remote config includes
this build. Use `open -n /Applications/WeChat.app` again to launch another
instance. Update disabling is not included for this build.

## Validation

- Release build succeeded on macOS 27.2 (Apple Silicon).
- All four entries were patched and verified on the universal dylib.
- Unicorn emulation passed 16 recall-predicate cases across both
  architectures, and both patched multi-instance predicates returned true.
- Standard `codesign --verify` passed for the installed app and dylib.
- Two main WeChat processes remained running simultaneously on macOS 27.2.
- Real login/recall behavior and native Intel execution have not been tested.
- Additional `codesign --verify --deep --strict` fails on XPlayer's
  `vk_swiftshader_icd.json` after the inherited deep ad-hoc signing procedure;
  the original app passes that stricter check.
