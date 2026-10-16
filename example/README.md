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

## OCI Container image

the example here also demonstrates how to build and run busybox in a
container image, using [https://codeberg.org/jeffective/oci](https://codeberg.org/jeffective/oci):

```shell
$ zig build oci-archive -Dtarget=x86_64-linux-musl
$ skopeo copy oci-archive:zig-out/bin/oci-image.tar containers-storage:codeberg.org/dasimmet/busybox:latest
$ podman run -it --rm codeberg.org/dasimmet/busybox:latest
/ # ls -alsh /bin/
total 7M     
  12.0K drwxrwxr-x    2 0        0          12.0K Jan  1  1970 .
   4.0K dr-xr-xr-x    1 0        0           4.0K Oct 16 15:33 ..
      0 lrwxrwxrwx    1 0        0              7 Jan  1  1970 [ -> busybox
      0 lrwxrwxrwx    1 0        0              7 Jan  1  1970 [[ -> busybox
      0 lrwxrwxrwx    1 0        0              7 Jan  1  1970 acpid -> busybox
      0 lrwxrwxrwx    1 0        0              7 Jan  1  1970 addgroup -> busybox
      0 lrwxrwxrwx    1 0        0              7 Jan  1  1970 adduser -> busybox
      0 lrwxrwxrwx    1 0        0              7 Jan  1  1970 adjtimex -> busybox
      0 lrwxrwxrwx    1 0        0              7 Jan  1  1970 arch -> busybox
      0 lrwxrwxrwx    1 0        0              7 Jan  1  1970 arp -> busybox
      0 lrwxrwxrwx    1 0        0              7 Jan  1  1970 arping -> busybox
      0 lrwxrwxrwx    1 0        0              7 Jan  1  1970 ascii -> busybox
      0 lrwxrwxrwx    1 0        0              7 Jan  1  1970 ash -> busybox
      0 lrwxrwxrwx    1 0        0              7 Jan  1  1970 awk -> busybox
...
```
