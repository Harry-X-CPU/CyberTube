# CyberTube 0.3.3 (Cyberpunk 2077 mod)

- `native/src`: C++ source of `red4ext/plugins/CyberTube/CyberTube.dll`
- `r6`: the redscript and TweakXL files, exactly as shipped
- The three .exe files in the download are unmodified third-party programs, see `THIRD-PARTY.txt`

## Building CyberTube.dll

1. Install Visual Studio 2022 Build Tools (C++, x64).
2. Put RED4ext.SDK (https://github.com/WopsS/RED4ext.SDK) in `native/RED4ext.SDK`.
3. In an "x64 Native Tools" prompt, in `native`:

```
cl /nologo /std:c++20 /O2 /MT /EHa /W3 /utf-8 /D_CRT_SECURE_NO_WARNINGS /DUNICODE /D_UNICODE /LD /IRED4ext.SDK\include src\plugin.cpp src\player.cpp src\bink_hook.cpp /Fe:CyberTube.dll /link user32.lib ole32.lib shell32.lib advapi32.lib
```
