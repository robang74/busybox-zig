# Libbusybox example

this example builds `libbusybox` and statically links a zig executable
against it, showcasing how to include its features.

```shell
$ cd example
$ zig build run

Hello from Zig linked against libbb!

bb_basename("/var/log/busybox/messages.log") = "messages.log"

make_human_readable_str(1024) = "1.0K"
make_human_readable_str(1048576) = "1.0M"
make_human_readable_str(52428800) = "50.0M"
make_human_readable_str(3221225472) = "3.0G"

Calling echo_main from translated C module:
  > Hello from BusyBox echo_main in Zig!
  (exit code: 0)
```
