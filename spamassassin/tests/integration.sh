#!/usr/bin/env bash
set -euo pipefail

image="${IMAGE:-spamassassin-integration}"
container="spamassassin-integration-$$"
output_dir="${RUNNER_TEMP:-/tmp}/spamassassin-integration"
fixture="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/known-spam.eml"
mkdir -p "$output_dir"
dcc_dir="$(mktemp -d "${RUNNER_TEMP:-/tmp}/spamassassin-dcc.XXXXXX")"
bayes_dir="$(mktemp -d "${RUNNER_TEMP:-/tmp}/spamassassin-bayes.XXXXXX")"
bayes_base="/var/lib/spamassassin/.spamassassin/bayes"
stage=initialization

cleanup() {
    status=$?
    if (( status != 0 )); then
        printf '::error title=SpamAssassin integration failed::stage=%s status=%s\n' "$stage" "$status" >&2
    fi
    docker logs "$container" >"$output_dir/spamd.log" 2>&1 || true
    if (( status != 0 )); then
        echo "--- spamd log (last 200 lines) ---" >&2
        tail -200 "$output_dir/spamd.log" >&2 || true
    fi
    docker rm -f "$container" >/dev/null 2>&1 || true
    # The container may have changed the temporary directory's ownership.
    # Use the image's root user to make it removable by the CI runner.
    docker run --rm --user root --entrypoint /bin/sh \
        --volume "$dcc_dir:/var/dcc" \
        --volume "$bayes_dir:/var/lib/spamassassin" "$image" \
        -c 'chmod -R a+rwX /var/dcc /var/lib/spamassassin' >/dev/null 2>&1 || true
    rm -rf "$dcc_dir" "$bayes_dir" || true
}
trap cleanup EXIT

start_container() {
    docker run --detach --name "$container" --publish 127.0.0.1:783:783 \
        --volume "$dcc_dir:/var/dcc" \
        --volume "$bayes_dir:/var/lib/spamassassin" "$image" >/dev/null
}

wait_for_spamd() {
    for _ in {1..60}; do
        if docker logs "$container" 2>&1 | grep -q 'spamd: server started'; then
            return 0
        fi
        if [[ "$(docker inspect --format '{{.State.Running}}' "$container")" != "true" ]]; then
            echo "The SpamAssassin container exited during startup." >&2
            return 1
        fi
        sleep 2
    done
    echo "spamd did not report that it started within 120 seconds." >&2
    return 1
}

# Reproduce the Ansible bind mount with an empty DCC directory owned by the
# container's debian-spamd user. Leave the Bayes directory root-owned to test
# the entrypoint's ownership repair. Query IDs instead of assuming a fixed UID.
docker run --rm --user root --entrypoint /bin/sh \
    --volume "$dcc_dir:/var/dcc" "$image" \
    -c 'chown "$(id -u debian-spamd):$(id -g debian-spamd)" /var/dcc'
start_container
wait_for_spamd

echo "spamd started successfully with an empty DCC volume."

docker exec "$container" test -x /usr/local/bin/cdcc
docker exec "$container" test -x /usr/local/bin/dccproc
docker exec --user debian-spamd "$container" test -s /var/dcc/map
if ! docker exec "$container" spamassassin --lint >"$output_dir/lint.log" 2>&1; then
    cat "$output_dir/lint.log" >&2
    exit 1
fi

stage=bayes-learning

# The bind-mounted Bayes directory must be usable by the same UID as spamd.
# Learn one real message and sync it before checking the persistent files.
docker exec --user debian-spamd "$container" test -d /var/lib/spamassassin/.spamassassin
docker exec --user debian-spamd "$container" test -w /var/lib/spamassassin/.spamassassin
if ! docker exec -i --user debian-spamd --env HOME=/var/lib/spamassassin \
    "$container" /usr/bin/sa-learn --spam --no-sync --dbpath "$bayes_base" \
    <"$fixture" >"$output_dir/sa-learn.out" 2>"$output_dir/sa-learn.err"; then
    cat "$output_dir/sa-learn.err" >&2
    exit 1
fi
if ! docker exec --user debian-spamd --env HOME=/var/lib/spamassassin \
    "$container" /usr/bin/sa-learn --sync --dbpath "$bayes_base" \
    >"$output_dir/sa-learn-sync.out" 2>"$output_dir/sa-learn-sync.err"; then
    cat "$output_dir/sa-learn-sync.err" >&2
    exit 1
fi
docker exec --user debian-spamd "$container" test -s "${bayes_base}_toks"
docker exec --user debian-spamd "$container" test -s "${bayes_base}_seen"

bayes_uid="$(docker exec "$container" id -u debian-spamd)"
bayes_gid="$(docker exec "$container" id -g debian-spamd)"
# The entrypoint intentionally changes the bind-mount owner. The CI runner
# cannot necessarily traverse that host directory after the change, so inspect
# the ownership through the container rather than from the host.
bayes_owner="$(docker exec "$container" stat -c '%u:%g' /var/lib/spamassassin/.spamassassin)"
if [[ "$bayes_owner" != "$bayes_uid:$bayes_gid" ]]; then
    echo "The Bayes state directory has the wrong owner: expected $bayes_uid:$bayes_gid, got $bayes_owner." >&2
    exit 1
fi

stage=dcc-info

if ! docker exec --user debian-spamd --env HOME=/var/lib/spamassassin \
    "$container" /usr/local/bin/cdcc -q -h /var/dcc info \
    >"$output_dir/cdcc.info" 2>&1; then
    cat "$output_dir/cdcc.info" >&2
    exit 1
fi
cat "$output_dir/cdcc.info"
for server in dcc1.dcc-servers.net dcc2.dcc-servers.net dcc3.dcc-servers.net \
    dcc4.dcc-servers.net dcc5.dcc-servers.net; do
    if ! grep -q "$server" "$output_dir/cdcc.info"; then
        echo "Public DCC server $server was not reported by cdcc." >&2
        exit 1
    fi
done

stage=dcc-scan

# Test mode prevents learning or reporting the message to external databases.
# A successful DCC query must return an X-DCC header in the plugin debug log.
if ! docker exec -i --user debian-spamd --env HOME=/var/lib/spamassassin \
    "$container" spamassassin -t -D dcc <"$fixture" \
    >"$output_dir/dcc-scan.log" 2>&1; then
    cat "$output_dir/dcc-scan.log" >&2
    exit 1
fi
cat "$output_dir/dcc-scan.log"
if ! grep -Eq "dcc(proc|ifd) responded with 'X-DCC" "$output_dir/dcc-scan.log"; then
    echo "SpamAssassin did not receive an X-DCC response." >&2
    exit 1
fi

stage=spamc-scan

# Exercise the actual daemon/client path as well as the direct scanner test.
if ! docker exec -i --user debian-spamd --env HOME=/var/lib/spamassassin \
    "$container" spamc -d 127.0.0.1 -p 783 <"$fixture" \
    >"$output_dir/spamc.out" 2>"$output_dir/spamc.err"; then
    cat "$output_dir/spamc.err" >&2
    exit 1
fi
cat "$output_dir/spamc.err" >&2
if ! grep -q 'X-Spam-Status: Yes' "$output_dir/spamc.out"; then
    echo "spamd did not classify the GTUBE message as spam." >&2
    cat "$output_dir/spamc.out" >&2
    exit 1
fi

docker logs "$container" >"$output_dir/spamd-after-scan.log" 2>&1
if ! grep -Eq "dcc(proc|ifd) responded with 'X-DCC" "$output_dir/spamd-after-scan.log"; then
    echo "spamd did not log an X-DCC response for the spamc scan." >&2
    tail -200 "$output_dir/spamd-after-scan.log" >&2
    exit 1
fi

stage=spamc-tempfail

# An unavailable spamd must be a temporary failure, not safe-fallback success.
set +e
docker exec --user debian-spamd --env HOME=/var/lib/spamassassin \
    "$container" /usr/bin/spamc -d 127.0.0.1 -p 1 \
    --connect-timeout 1 --timeout 1 -x -X \
    <"$fixture" >"$output_dir/spamc-unavailable.out" \
    2>"$output_dir/spamc-unavailable.err"
spamc_status=$?
set -e
if [[ "$spamc_status" -ne 75 ]]; then
    printf '::error title=SpamAssassin integration failed::spamc_status=%s expected=75\n' "$spamc_status" >&2
    echo "spamc -x -X returned $spamc_status instead of EX_TEMPFAIL (75)." >&2
    cat "$output_dir/spamc-unavailable.err" >&2
    exit 1
fi

echo "SpamAssassin detected the known-spam message and DCC returned an X-DCC response."

stage=recreation

# Add a sentinel entry before recreating the container. DCC can legitimately
# update RTT data in the map during scans, so a checksum is not a valid test of
# preservation. The sentinel must survive if initialization is idempotent.
docker exec --user debian-spamd --env HOME=/var/lib/spamassassin \
    "$container" /usr/local/bin/cdcc -q -h /var/dcc \
    "add 192.0.2.1 RTT+1000 ms anon"

docker stop "$container" >/dev/null
docker rm "$container" >/dev/null
start_container
wait_for_spamd

stage=persistence

# The learned database must survive the same recreation as the DCC map.
docker exec --user debian-spamd "$container" test -s "${bayes_base}_toks"
docker exec --user debian-spamd "$container" test -s "${bayes_base}_seen"

if ! docker exec --user debian-spamd --env HOME=/var/lib/spamassassin \
    "$container" /usr/local/bin/cdcc -q -h /var/dcc info \
    >"$output_dir/cdcc-after-restart.info" 2>&1; then
    cat "$output_dir/cdcc-after-restart.info" >&2
    exit 1
fi
cat "$output_dir/cdcc-after-restart.info"
if ! grep -q '192\.0\.2\.1' "$output_dir/cdcc-after-restart.info"; then
    echo "The existing DCC map was replaced when the container was recreated." >&2
    exit 1
fi

echo "DCC map initialization and Bayes persistence are idempotent across container recreation."
