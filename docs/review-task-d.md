claude : Permission allow rule "Read(*)" adds nothing to Read's default, which already runs without asking in the 
working directories. "Read" alone allows every path. Older versions of Claude Code treat "Read(*)" as "Read", and this 
version will too if Anthropic turns this change off.
No linha:7 caractere:93
+ ... pData\Local\Temp\opencode\task-d-prompt.txt" | claude -p 2>&1 | Out-F ...
+                                                    ~~~~~~~~~~~~~~
    + CategoryInfo          : NotSpecified: (Permission allo...his change off.:String) [], RemoteException
    + FullyQualifiedErrorId : NativeCommandError
 
Permission allow rule "Edit(*)" lets Edit run without asking only in the working directories. "Edit" alone allows 
every path. Older versions of Claude Code treat "Edit(*)" as "Edit", and this version will too if Anthropic turns this 
change off.
Permission allow rule "Write(*)" lets Write run without asking only in the working directories. "Write" alone allows 
every path. Older versions of Claude Code treat "Write(*)" as "Write", and this version will too if Anthropic turns 
this change off.
Permission allow rule "Glob(*)" adds nothing to Glob's default, which already runs without asking in the working 
directories. "Glob" alone allows every path. Older versions of Claude Code treat "Glob(*)" as "Glob", and this version 
will too if Anthropic turns this change off.
Permission allow rule "Grep(*)" adds nothing to Grep's default, which already runs without asking in the working 
directories. "Grep" alone allows every path. Older versions of Claude Code treat "Grep(*)" as "Grep", and this version 
will too if Anthropic turns this change off.
Permission allow rule (..\..\.claude\settings.json): Write(**/*.js) is not matched by file permission checks ÔÇö only 
Edit(path) rules are. Use Edit(**/*.js) instead (Edit rules cover all file-editing tools).
Permission allow rule (..\..\.claude\settings.json): Write(**/*.ts) is not matched by file permission checks ÔÇö only 
Edit(path) rules are. Use Edit(**/*.ts) instead (Edit rules cover all file-editing tools).
Permission allow rule (..\..\.claude\settings.json): Write(**/*.py) is not matched by file permission checks ÔÇö only 
Edit(path) rules are. Use Edit(**/*.py) instead (Edit rules cover all file-editing tools).
**device-factory review: 16 issues, most severe first**

1. **Clones share one device identity.** `scripts/device:110-111` copies all of `df-template-data` into the new volume. That carries over the SSAID/android_id, GSF/GMS IDs, keystore, accounts and `persist.*` props from `/data/property/persistent_properties`. The `persist.*` values can override the `persist.sys.timezone` boot argument. The copy also doesn't check that the template is stopped. Patch:
   ```bash
   [[ -z $(docker ps -q --filter volume=df-template-data) ]] || die "Template volume in use"
   docker run --rm --network none -v df-template-data:/src:ro -v "$volume:/dst" busybox:1.36 sh -c \
     'cp -a /src/. /dst/ && rm -rf /dst/system/users/0/settings_ssaid.xml /dst/property/persistent_properties \
      /dst/misc/keystore /dst/system_ce/0/accounts_ce.db* /dst/system_de/0/accounts_de.db* \
      /dst/data/com.google.android.gms /dst/data/com.google.android.gsf'
   ```

2. **Compose shares the host binder with every instance.** `compose/docker-compose.base.yml:19-23` bind-mounts `/dev/binderfs` from the host. All instances then share one binder context, and their service managers collide. The script avoids this on purpose (`lib.sh:85-86`). Patch: delete the bind mount (lines 16-23). `privileged: true` already lets redroid mount its own binderfs.

3. **Compose leaks `PROXY` and every state key into the Android container.** `docker-compose.base.yml:12-13` uses `env_file` with the state file, so `PROXY` (which may hold credentials), `INSTANCE`, `VOLUME` and the rest end up in the container's environment. Compose also doesn't set the `ro.*` env vars the script sets with `-e` (`lib.sh:84`). Patch: remove `env_file:`. If the `ro.*` env vars are needed, add an `environment:` block that mirrors the `command:` entries.

4. **Compose has no per-instance serial.** In `docker-compose.base.yml:24-35`, `ro.serialno` is missing, so every compose instance gets the image's default serial. The script sets `ro.serialno=$container` (`lib.sh:77`). Patch: add `- "ro.serialno=df-${INSTANCE}"`. The script's serial `df-<name>` also exposes the instance name; consider a random, Samsung-like serial stored in the state file.

5. **Compose fails on the network the script already created.** At `docker-compose.base.yml:71-74`, Compose tries to own `df-<name>-net`, finds it without compose labels and errors out. The volume at lines 66-69 only gets a warning. Patch:
   ```yaml
   networks:
     egress:
       name: df-${INSTANCE}-net
       external: true
   ```
   Do the same for `data:` (`external: true`). Otherwise `compose down -v` deletes the instance volume.

6. **Reset and start ignore the recorded image.** `load_state` (`lib.sh:25-30`) never reads `REDROID_IMAGE` back, so `reset` relaunches with whatever the environment or default says (`lib.sh:6`). `reset` also re-reads the current profile YAML (`device:101`), so the state file and the running container can drift apart. Patch in `load_state`:
   ```bash
   REDROID_IMAGE=$(field "$file" REDROID_IMAGE); [[ -n $REDROID_IMAGE ]] || die "No image in $file"
   ```
   In `reset`, either rewrite the profile fields in the state file or build `props` from the state file instead of the YAML.

7. **`status` reports a missing container as "stopped".** `lib.sh:94` runs inside `$(status) || ÔÇª` (`device:33`, `device:103`), where `set -e` is off. A failed `docker inspect` leaves `running` empty and the function prints `stopped` with exit 0. Patch:
   ```bash
   running=$(docker inspect --type container -f '{{.State.Running}}' "$container" 2>/dev/null) || return 1
   ```

8. **`destroy` can get stuck.** At `device:118`, if the network is already gone or still has an endpoint (for example a gluetun container), `set -e` aborts before `rm -- "$file"`. The state file stays and destroy can never finish. Patch:
   ```bash
   docker rm -f "df-$name-vpn" 2>/dev/null || true
   if docker network inspect "$network" >/dev/null 2>&1; then docker network rm "$network"; fi
   ```

9. **`new` can orphan a network.** At `device:69`, the network is created before the state file (`device:73`), and the pre-check at line 66 doesn't look at networks. A leftover `df-<name>-net` makes `new` fail with no state file, and a failed state write leaves a network nobody owns. Patch: add `|| docker network inspect "$network" >/dev/null 2>&1` to the line-66 check, and move `docker network create` after the state write.

10. **Port allocation collides with adb and host services.** `lib.sh:41` starts at 5555. Ports 5555-5585 are adb's emulator auto-scan range, so each instance also shows up as `emulator-5554`. The loop also never checks whether the host port is actually free. Patch:
    ```bash
    port=6555
    while [[ ${reserved[$port]-} ]] || ss -Htln "sport = :$port" | grep -q .; do port=$((port+1)); done
    ```

11. **One bad state file breaks `list`.** At `device:28-35`, `select_instance` or `load_state` calls `die` on a file like `template.env` or a corrupt port, which kills the whole listing. Patch:
    ```bash
    ( select_instance "${base%.env}" && load_state && printf '%s\t%s\t%s\n' "$name" "$(status || echo missing)" "$port" ) || printf '%s\tINVALID\t-\n' "${base%.env}"
    ```

12. **`--proxy` silently does nothing.** At `device:49,76` the proxy is accepted and stored but never applied ("metadata only", line 71), so the instance goes out directly when the user thinks it's proxied. Patch: `[[ -z $proxy ]] || die "--proxy not implemented; use compose VPN mode"`, or wire it up for real.

13. **State values aren't safe as a Compose env file.** In `device:73-92`, `--env-file` interpolates `$VAR` in unquoted values and treats ` #` as the start of a comment. A proxy password containing `$` or ` #` gets corrupted. Patch: validate every value in the loop with `[[ $v =~ ^[A-Za-z0-9._:/@%+=,-]*$ ]] || die "Unsafe value"`. The fingerprint and model already pass.

14. **Gluetun setup is shared and unpinned.** `net/gluetun.env.example` plus `docker-compose.base.yml:51-61`:
    - One WireGuard key and address for all instances means they share an exit IP, and concurrent tunnels with the same key fight each other. Patch: `GLUETUN_ENV_FILE` default `../net/gluetun-${INSTANCE}.env`, one key per instance.
    - `qmcgaw/gluetun` is unpinned, and the `DNS_UPSTREAM_*` variable names have changed between releases. A rename can silently turn off DoT. Patch: pin a tag, e.g. `qmcgaw/gluetun:v3.40.0`.
    - `container_name: gluetun-${INSTANCE}` doesn't follow the `df-` scheme, so `destroy` misses it. Patch: `df-${INSTANCE}-vpn`.

15. **DNS in VPN mode is opt-in, not the default.** At `docker-compose.base.yml:36-37`, unless the user remembers to uncomment `redroid_net_dns1=127.0.0.1`, Android uses its default resolver (8.8.8.8) and opportunistic Private DNS. Gluetun's DNS server is bypassed, though the traffic still goes through the tunnel. Patch: ship `docker-compose.vpn.yml` as an override that sets `network_mode`, the DNS argument and `ports: !reset []`, so turning on the VPN can't leave the DNS line commented out. Also set `DOT_PRIVATE_ADDRESS`/IPv6 blocking per the Gluetun docs.

16. **Profile `release`/`sdk` are never checked against the image.** `devices/s22.yaml:7-9` claims Android 13 / SDK 33, but `read_profile` (`lib.sh:51`) ignores those keys. Overriding `REDROID_IMAGE` with, say, redroid 12 boots with a 13 fingerprint. Patch: read `sdk` and, after the first boot, compare it with `adb shell getprop ro.build.version.sdk`, or require the image tag to contain `release`.

Minor: a stale `.lock` after SIGKILL blocks every later command (`device:19`); consider `flock` on `$STATE/.lock` instead. `destroy`/`reset` should also run `adb disconnect 127.0.0.1:$port` so the adb server doesn't keep a stale entry for a reused port.
