# Spamassassin 4.0.3 docker image based on debian-forky

FROM debian:forky

ENV DEBIAN_FRONTEND=noninteractive

COPY ./etc/default /etc/default
COPY ./etc/init.d /etc/init.d
COPY ./docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh

RUN apt update && \
    apt dist-upgrade -y && \
    apt install --no-install-recommends -y ca-certificates bash apt-utils sudo procps gpg gpg-agent && \
    apt install \
      -y \
      --no-install-recommends \
      -o Dpkg::Options::="--force-confdef" \
      -o Dpkg::Options::="--force-confold" \
      sa-compile spamassassin spamc spamd && \
    apt install --no-install-recommends -y build-essential wget libwrap0-dev libwrap0 ncompress && \
    mkdir -p /var/dcc /var/lib/spamassassin/.spamassassin && \
    wget -q https://www.dcc-servers.net/dcc/source/dcc.tar.Z -O /tmp/dcc.tar.Z && \
    tar xZf /tmp/dcc.tar.Z -C /tmp && \
    cd /tmp/dcc-* && \
    ./configure --disable-dccm --disable-server --disable-dccifd --with-uid=debian-spamd --homedir=/var/dcc --bindir=/usr/local/bin && \
    make -j"$(nproc)" && \
    make install && \
    test -x /usr/local/bin/cdcc && \
    test -x /usr/local/bin/dccproc && \
    cd / && \
    rm -rf /tmp/dcc-* /tmp/dcc.tar.Z && \
    apt-mark manual libwrap0 && \
    apt purge -y build-essential wget libwrap0-dev ncompress && \
    apt autoremove -y && \
    ldd /usr/local/bin/dccproc > /tmp/dccproc.ldd && \
    ! grep -q 'not found' /tmp/dccproc.ldd && \
    rm -f /tmp/dccproc.ldd /etc/default/spamd

# Load DCC only after its client programs have been installed. Plugin loading
# belongs in .pre files; settings belong in .cf files.
COPY ./etc/spamassassin/local.pre /etc/spamassassin/local.pre
COPY ./etc/spamassassin/local.cf /etc/spamassassin/local.cf
COPY ./etc/spamassassin/dcc.cf /etc/spamassassin/dcc.cf

RUN spamassassin --lint -L && \
    chown -R debian-spamd:debian-spamd /var/lib/spamassassin && \
    chown -R debian-spamd:debian-spamd /var/dcc && \
    ln -sfn /etc/default/spamassassin /etc/default/spamd && \
    chmod 755 /usr/local/bin/docker-entrypoint.sh && \
    rm -rf /var/lib/apt/lists/*

EXPOSE 783

CMD ["/usr/local/bin/docker-entrypoint.sh"]
