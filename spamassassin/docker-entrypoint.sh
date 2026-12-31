#!/bin/sh
set -eu

# Keep spamd in the foreground: Docker needs it to remain PID 1 and receive
# termination signals. The defaults file supplies the existing spamd options.
OPTIONS=""
. /etc/default/spamd

# Do not allow a daemonize option in a customized defaults file to detach
# spamd from the container. Log to stderr because there is no syslog daemon.
# OPTIONS is intentionally word-split into individual command-line arguments.
# shellcheck disable=SC2086
exec /usr/sbin/spamd $OPTIONS --no-daemonize --syslog=stderr
