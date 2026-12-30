# Notices

Thanh, Vietnamese typing for macOS
Copyright (C) 2026 hoangtrung99

Thanh is free software: you can redistribute it and/or modify it under the terms of the GNU General Public License
version 3, as published by the Free Software Foundation. It is distributed WITHOUT ANY WARRANTY. See [LICENSE](LICENSE).

## xKey

Typing rules, lists of apps and delays come from xKey. They were rewritten in Rust and Swift, and changed, from
December 2026 on.

- Source: https://github.com/xmannv/xkey
- Copyright (C) 2025-2026 XKey Contributors
- License: GPL-3.0

xKey in turn is based on:

- OpenKey, https://github.com/tuyenvm/OpenKey, Copyright (C) 2019 Tuyen Mai, GPL-3.0
- UniKey, https://www.unikey.org, Copyright (C) 2000-2005 Pham Kim Long, LGPL-2.0-or-later, used here under GPL-3.0

xKey was published under the MIT License before. Contributions made under it keep this notice:

```text
MIT License

Copyright (c) 2025 XKey

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Word lists

- `engine/src/english.rs`: chosen from [FrequencyWords](https://github.com/hermitdave/FrequencyWords) by Hermit Dave,
  made from OpenSubtitles, [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). Filtered, and words were added.
- `engine/src/doubled.txt`: from the test words of xKey (GPL-3.0) and the manual pages of macOS. Words were added.
- `engine/src/syllable.rs`: the rhymes in the syllables of [hunspell-vi](https://github.com/1ec5/hunspell-vi) by Minh Nguyễn, Ivan Garcia
  and others (GPLv2), which goes back to the word list of the Free Vietnamese Dictionary Project of Hồ Ngọc Đức.
- `engine/src/fill.rs`: made from those syllables, in an order that was counted in
  [OpenSubtitles 2018](https://opus.nlpl.eu/legacy/OpenSubtitles-v2018.php) by OPUS, from http://www.opensubtitles.org/, and in the Vietnamese Wikipedia.
