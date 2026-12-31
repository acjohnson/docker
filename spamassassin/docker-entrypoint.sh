#!/bin/sh
set -eu

# Keep spamd in the foreground: Docker needs it to remain PID 1 and receive
# termination signals. The defaults file supplies the existing spamd options.
OPTIONS=""
. /etc/default/spamd

# A bind mount of /var/dcc hides the map created by DCC's make install.
# Initialize a missing or empty map as the user that runs spamd, but never
# replace an existing nonempty map containing site-specific configuration.
if [ ! -s /var/dcc/map ]; then
    # Remove only an empty placeholder; cdcc refuses to create over it.
    rm -f /var/dcc/map
    runuser -u debian-spamd -- /usr/local/bin/cdcc -q -h /var/dcc \
        "new map; load -" <<'EOF'
dcc1.dcc-servers.net RTT+1000 ms anon
dcc2.dcc-servers.net RTT+1000 ms anon
dcc3.dcc-servers.net RTT+1000 ms anon
dcc4.dcc-servers.net RTT+1000 ms anon
dcc5.dcc-servers.net RTT+1000 ms anon
EOF
    test -s /var/dcc/map
fi

# /var/lib/spamassassin is bind-mounted by Ansible, hiding the image's
# pre-created state directory. Recreate it and repair ownership left by older
# root-run learning jobs before spamd or sa-learn uses the shared Bayes DB.
# This does not touch the DCC map or replace any existing database files.
install -d -o debian-spamd -g debian-spamd -m 0700 \
    /var/lib/spamassassin/.spamassassin
chown -R debian-spamd:debian-spamd /var/lib/spamassassin
chmod 0700 /var/lib/spamassassin/.spamassassin

# Do not allow a daemonize option in a customized defaults file to detach
# spamd from the container. Log to stderr because there is no syslog daemon.
# OPTIONS is intentionally word-split into individual command-line arguments.
# shellcheck disable=SC2086
exec /usr/sbin/spamd $OPTIONS --no-daemonize --syslog=stderr
