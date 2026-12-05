# Security

tinySA Screen talks to a tinySA over USB, and to other programs through files and a control socket in your home
folder (`~/Library/Caches/tinySA Screen/control.sock`, open to your user only) or, as `tinysa-screen mcp`, over the
standard input and output of the AI app that starts it. It opens no network connections.

If you find a security problem, please report it privately through
[a security advisory](https://github.com/tolgabalci/tinysa-screen/security/advisories/new) rather than an issue. You'll
get an answer within a week. Fixes go into the latest release.
