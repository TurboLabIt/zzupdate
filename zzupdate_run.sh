#!/usr/bin/env bash
echo ""

SCRIPT_NAME=zzupdate
source "/usr/local/turbolab.it/bash-fx/bash-fx.sh"
fxHeader "🔃 zzupdate 🔃"
rootCheck
fxConfigLoader "$1"

## no apt question may stop the run. A repository that changes its Label/Origin/Codename (e.g. "PPA for PHP" ➡️
## "PPA for PHP (deprecated)") must be accepted: "apt update" on a terminal (multissh runs "ssh -tt") asks [y/N] and
## waits forever, with no terminal it fails. Our apt-get update has --allow-releaseinfo-change, but the setup.sh below
## (bash-fx, zzalias, ...) and ADDITIONAL_UPDATE_SCRIPT run their own via sudo, which drops APT_CONFIG: a drop-in
## reaches them all. Deleted on exit, Ctrl+C or a dropped SSH included: apt outside of zzupdate keeps asking
ZZUPDATE_APT_CONF=/etc/apt/apt.conf.d/99zzupdate-running
printf '%s\n' '// zzupdate is running: deleted when it ends' 'Acquire::AllowReleaseInfoChange "true";' > "${ZZUPDATE_APT_CONF}"
trap 'rm -f "${ZZUPDATE_APT_CONF}"' EXIT

## update bash-fx itself (its setup.sh self-skips if freshly fetched), then re-source it
bash "/usr/local/turbolab.it/bash-fx/setup.sh"
source "/usr/local/turbolab.it/bash-fx/bash-fx.sh"

## update every script by TurboLab.it
ZZSCRIPT_DIRS=($(find $INSTALL_DIR_PARENT -maxdepth 1 -type d))

for ZZSCRIPT_DIR in "${ZZSCRIPT_DIRS[@]}"; do

  ZZSCRIPT_DIR_NAME=$(basename "${ZZSCRIPT_DIR}")

  if [ "${ZZSCRIPT_DIR}/" = "$SCRIPT_DIR" ] || [ ! -d "${ZZSCRIPT_DIR}/.git" ] || [ "${ZZSCRIPT_DIR_NAME}" = "bash-fx" ]; then
    continue
  fi

  fxTitle "***** Update ${ZZSCRIPT_DIR}... *****"
  ## -c trusts the dir for this command only ("config --global --add" would append a duplicate line to root's .gitconfig on every run)
  git -C "$ZZSCRIPT_DIR" -c safe.directory="$ZZSCRIPT_DIR" config core.fileMode false

  ## mirror origin. fetch && reset: an offline run must leave the repo untouched
  git -C "$ZZSCRIPT_DIR" -c safe.directory="$ZZSCRIPT_DIR" fetch --depth 1 \
    && git -C "$ZZSCRIPT_DIR" -c safe.directory="$ZZSCRIPT_DIR" reset --hard @{upstream}

  git -C "$ZZSCRIPT_DIR" -c safe.directory="$ZZSCRIPT_DIR" gc --prune=all

  if [ -f "${ZZSCRIPT_DIR}/setup.sh" ]; then
    bash "${ZZSCRIPT_DIR}/setup.sh"
  fi

done


## bitbucket.org refuses git-over-SSH from 2026-11-12: it moves to ssh.bitbucket.org (same host keys).
## The system-wide rewrite covers every clone, submodule and composer/npm dependency of every user.
## It must run before the custom update script, which may pull from Bitbucket
# https://community.atlassian.com/forums/discussion/3234032/
fxSshSetKnownHosts

fxTitle "🪣 Bitbucket SSH: git@bitbucket.org ➡️ git@ssh.bitbucket.org"
git config --system --replace-all url."git@ssh.bitbucket.org:".insteadOf "git@bitbucket.org:"
git config --system --replace-all url."ssh://git@ssh.bitbucket.org/".insteadOf "ssh://git@bitbucket.org/"
fxOK "Rewritten system-wide (/etc/gitconfig)"


## run a custom update script (if configured)
if [ ! -z "${ADDITIONAL_UPDATE_SCRIPT}" ]; then
  fxTitle "💨 Running ${ADDITIONAL_UPDATE_SCRIPT}..."
  bash "$ADDITIONAL_UPDATE_SCRIPT"
fi


fxTitle "🦘 Release channel switching"
if [ "$SWITCH_PROMPT_TO_NORMAL" = "1" ]; then

  fxInfo "Switching to the 'normal' release channel (if 'never' or 'lts')"
  sed -i -E 's/Prompt=(never|lts)/Prompt=normal/g' "/etc/update-manager/release-upgrades"

else

  fxInfo "🐇 Channel switching is disabled: using pre-existing setting"
fi


fxTitle "🌎 Nginx sign key update"
if [ "$NGINX_SIGN_KEY_UPDATE" = "1" ]; then

  NGINX_SIGN_KEY_PATH=/usr/share/keyrings/nginx-archive-keyring.gpg
  if [ -f "$NGINX_SIGN_KEY_PATH" ]; then

    fxInfo "Nginx sign key detected"
    ZZUPDATE_NGINX_CURRENT_DATE=$(date +%s)
    NGINX_SIGN_KEY_MOD_DATE=$(stat -c %Y "$NGINX_SIGN_KEY_PATH")
    NGINX_SIGN_KEY_AGE=$((ZZUPDATE_NGINX_CURRENT_DATE - NGINX_SIGN_KEY_MOD_DATE))
    ## 3 months
    ZZUPDATE_NGINX_AGE_THRESHOLD=$((90 * 24 * 60 * 60))

    # Check if the file is older than 3 months
    if [ $NGINX_SIGN_KEY_AGE -gt $ZZUPDATE_NGINX_AGE_THRESHOLD ]; then

      fxInfo "Updating the sign key..."
      NGINX_SIGN_KEY_TMP=$(mktemp)
      curl -fsSL https://nginx.org/keys/nginx_signing.key | gpg --dearmor > "$NGINX_SIGN_KEY_TMP"

      ## a failed download dearmors to an empty file: it must never replace the working key
      if [ -s "$NGINX_SIGN_KEY_TMP" ]; then

        install -m 644 "$NGINX_SIGN_KEY_TMP" "$NGINX_SIGN_KEY_PATH"
        fxOK "Sign key updated"

      else

        fxWarning "Sign key download failed: the current one is kept, the next run tries again"
      fi

      rm -f "$NGINX_SIGN_KEY_TMP"

    else
    
      fxOK "The sign key is recent"
    fi
	
  else
  
    fxInfo "🐇 Skipped (nginx sign key not detected)"
  fi

else

  fxInfo "🐇 Skipped (disabled in config)"
fi


fxTitle "🌎 MySQL sign key update"
if [ "$MYSQL_SIGN_KEY_UPDATE" = "1" ]; then

  MYSQL_SIGN_KEY_PATH=/usr/share/keyrings/mysql.gpg
  if [ -f "$MYSQL_SIGN_KEY_PATH" ]; then

    fxInfo "MySQL sign key detected"
    ZZUPDATE_MYSQL_CURRENT_DATE=$(date +%s)
    MYSQL_SIGN_KEY_MOD_DATE=$(stat -c %Y "$MYSQL_SIGN_KEY_PATH")
    MYSQL_SIGN_KEY_AGE=$((ZZUPDATE_MYSQL_CURRENT_DATE - MYSQL_SIGN_KEY_MOD_DATE))
    ## 3 months
    ZZUPDATE_MYSQL_AGE_THRESHOLD=$((90 * 24 * 60 * 60))

    # Check if the file is older than 3 months
    if [ $MYSQL_SIGN_KEY_AGE -gt $ZZUPDATE_MYSQL_AGE_THRESHOLD ]; then

      fxInfo "Updating the sign key..."
      MYSQL_SIGN_KEY_TMP=$(mktemp)
      curl -fsSL https://raw.githubusercontent.com/TurboLabIt/webstackup/refs/heads/master/config/mysql/key.pgp \
        | gpg --dearmor > "$MYSQL_SIGN_KEY_TMP"

      ## a failed download dearmors to an empty file: it must never replace the working key
      if [ -s "$MYSQL_SIGN_KEY_TMP" ]; then

        install -m 644 "$MYSQL_SIGN_KEY_TMP" "$MYSQL_SIGN_KEY_PATH"
        fxOK "Sign key updated"

      else

        fxWarning "Sign key download failed: the current one is kept, the next run tries again"
      fi

      rm -f "$MYSQL_SIGN_KEY_TMP"

    else

      fxOK "The sign key is recent"
    fi

  else

    fxInfo "🐇 Skipped (MySQL sign key not detected)"
  fi

else

  fxInfo "🐇 Skipped (disabled in config)"
fi


fxTitle "🐘 PHP repository: ppa:ondrej/php ➡️ packages.sury.org"
## the PPA is frozen, no more updates: the PHP packages for Ubuntu are now published at https://packages.sury.org/php/
# https://launchpad.net/~ondrej/+archive/ubuntu/php
# https://packages.sury.org/php/README.txt

## apt itself tells which files enable the PPA: any file name, both formats (.list and .sources), disabled entries left out
ONDREJ_PPA_URL='https?://ppa\.launchpad(content)?\.net/ondrej/php/ubuntu'
APT_ACTIVE_SOURCES=$(apt-get indextargets --no-release-info --format '$(REPO_URI) $(SOURCESENTRY)' 2>/dev/null)
ONDREJ_PPA_FILES=$(echo "${APT_ACTIVE_SOURCES}" | grep -E "^${ONDREJ_PPA_URL}" | cut -d' ' -f2 | cut -d: -f1 | sort -u)
SURY_PHP_SUITE=$(source /etc/os-release; echo "${UBUNTU_CODENAME}")

if [ -z "${ONDREJ_PPA_FILES}" ]; then

  fxInfo "🐇 Skipped (ppa:ondrej/php not detected)"

elif ! curl -fsSL -o /dev/null "https://packages.sury.org/php/dists/${SURY_PHP_SUITE}/main/binary-$(dpkg --print-architecture)/Release"; then

  ## not published for the old Ubuntu releases (20.04 and before), for which the PPA is empty by now
  fxWarning "packages.sury.org has no PHP for ##${SURY_PHP_SUITE}##, or it's unreachable: the PPA is kept, but it gives no more updates"

elif dpkg-query -W -f '${db:Status-Status}\n' libpcre2-8-0:i386 libxml2:i386 2>/dev/null | grep -qx "installed"; then

  ## packages.sury.org replaces these libraries, but it has no i386 packages: the 32-bit copies (Steam, Wine, ...) can't
  ## follow, and the dist-upgrade below would remove either them or PHP itself
  fxWarning "32-bit libraries detected, packages.sury.org doesn't support them: the PPA is kept, but it gives no more updates"

else

  SURY_KEYRING_DEB=$(mktemp)

  ## noninteractive, --force-confnew: no question from the package may stop the run
  if curl -fsSL -o "${SURY_KEYRING_DEB}" https://packages.sury.org/debsuryorg-archive-keyring.deb \
    && DEBIAN_FRONTEND=noninteractive dpkg --force-confnew -i "${SURY_KEYRING_DEB}"; then

    for ONDREJ_PPA_FILE in ${ONDREJ_PPA_FILES}; do

      ## the file may enable other repositories too: only the paragraph (.sources) or the lines (.list) of the PPA go away
      if [[ "${ONDREJ_PPA_FILE}" == *.sources ]]; then
        sed -i -E "/./{H;\$!d};x;\~\n[^#\n][^\n]*${ONDREJ_PPA_URL}~d" "${ONDREJ_PPA_FILE}"
      else
        sed -i -E "\~${ONDREJ_PPA_URL}~d" "${ONDREJ_PPA_FILE}"
      fi

      if [ ! -s "${ONDREJ_PPA_FILE}" ]; then rm -f "${ONDREJ_PPA_FILE}"; fi

      fxOK "PPA removed from ##${ONDREJ_PPA_FILE}##"

    done

    ## it may be there already, in a file of its own (README.txt, debsuryorg-repository-php package): no duplicate.
    ## Otherwise: same file as webstackup script/php/install.sh, so that its next run replaces it
    if ! echo "${APT_ACTIVE_SOURCES}" | grep -qE '^https?://packages\.sury\.org/php/'; then

      cat > /etc/apt/sources.list.d/webstackup-ondrej-php.sources <<EOF
Types: deb
URIs: https://packages.sury.org/php/
Suites: ${SURY_PHP_SUITE}
Components: main
Signed-By: /usr/share/keyrings/debsuryorg-archive-keyring.gpg
EOF
    fi

    fxOK "PHP now comes from packages.sury.org"

  else

    fxWarning "The keyring of packages.sury.org can't be installed: the PPA is kept, the next run tries again"
  fi

  rm -f "${SURY_KEYRING_DEB}"
fi


fxTitle "🧹 Cleanup local cache"
apt-get clean

fxTitle "🔍 Update available packages informations"
apt-get update --allow-releaseinfo-change

fxTitle "📦 UPGRADE PACKAGES"

if [ "$KEEP_MAINTAINER_CONFIG_FILES" = "1" ]; then

  fxInfo "The maintainer's config files always win (the local ones are kept as *.dpkg-old)"

  ## --force-confnew alone: --force-confdef would bring back the default action, which is "keep the local file"
  ## --force-confmiss: put back a config file deleted locally
  ## ucf (config files handled by ucf instead of dpkg) reads the same --force-conf* policy from DPKG_FORCE, which dpkg exports to every maintainer script (ucf >= 3.0047, Ubuntu >= 25.04)
  ## UCF_FORCE_CONFFNEW must not be exported: grub's postinst sets its own UCF_FORCE_CONFFOLD=1 and ucf aborts when both are set (#5)
  ## UCF_FORCE_CONFFMISS has no opposite, so it's safe: older ucf ignores DPKG_FORCE and still needs it (a locally modified ucf file is kept there, unavoidable)
  DEBIAN_FRONTEND=noninteractive UCF_FORCE_CONFFMISS=YES \
    apt-get dist-upgrade -y --allow-downgrades \
      -o Dpkg::Options::="--force-confnew" -o Dpkg::Options::="--force-confmiss"

else

  apt-get dist-upgrade -y --allow-downgrades
fi

fxTitle "📦 Snap packages update"
if [ -x "$(command -v snap)" ]; then

  snap refresh

else

  fxInfo "🐇 Skipped (snap not detected)"
fi


fxTitle "📦 Flatpak packages update"
if [ -x "$(command -v flatpak)" ]; then

  ## root: the system-wide installation. The runtimes and their extensions (codecs-extra, GL, ...) come along
  flatpak update -y

  ## the runtimes no app uses anymore (an app moved to a newer one), with their extensions: "update" removes them only
  ## once they're end-of-life, months later. Runtimes installed by hand (SDKs, ...) are pinned by flatpak, so they stay.
  ## Blind spot: root doesn't see the users' --user apps (~/.local/share/flatpak), so a system runtime only they use goes
  flatpak uninstall --unused -y

else

  fxInfo "🐇 Skipped (flatpak not detected)"
fi


fxTitle "⚙️ Firmware upgrade"
if [ "$(fxContainerDetection silent)" = "1" ] && [ "$FIRMWARE_UPGRADE" = "1" ]; then

  fxInfo "🐋 Skipped (container detected)"

elif [ "$FIRMWARE_UPGRADE" = "1" ]; then

  if [ -z $(command -v fwupdmgr) ]; then apt-get install fwupd -y; fi

    fwupdmgr refresh --assume-yes
    fwupdmgr get-upgrades --assume-yes
    fwupdmgr update --assume-yes --no-reboot-check

else

  fxInfo "🐇 Skipped (disabled in config)"
fi


fxTitle "📦 Upgrading to a new release.."
if [ "$VERSION_UPGRADE" = "1" ] && [ "$VERSION_UPGRADE_SILENT" = "1" ]; then

  fxInfo "➡️ Silently upgrade to a new release, if any"
  do-release-upgrade -f DistUpgradeViewNonInteractive

elif [ "$VERSION_UPGRADE" = "1" ] && [ "$VERSION_UPGRADE_SILENT" = "0" ]; then

  fxInfo "➡️ Interactively upgrade to a new release, if any"
  do-release-upgrade

else

  fxInfo "🐇 Upgrade to a new release skipped (disabled in config)"
fi

if [ "$COMPOSER_UPGRADE" = "1" ]; then

  fxTitle "📦 Self-updating Composer..."

  if ! [ -x "$(command -v composer)" ]; then
    fxInfo "Composer is not installed"
  else
    XDEBUG_MODE=off composer self-update
  fi
fi


fxTitle "🐍 uv and Python update"
## the system-wide layout of webstackup script/python/install.sh
if [ -x /usr/local/bin/uv ] && [ -d /usr/local/share/uv/python ]; then

  ## uv first: each release knows a frozen list of Python versions
  /usr/local/bin/uv self update

  ## the installed minor versions, from their directories (e.g. cpython-3.15-linux-x86_64-gnu)
  UV_PYTHON_MINORS=$(ls /usr/local/share/uv/python | sed -nE 's/^cpython-([0-9]+\.[0-9]+)-linux.*/\1/p' | sort -uV)

  if [ ! -z "${UV_PYTHON_MINORS}" ]; then

    ## "install --upgrade", not "uv python upgrade": that one points python3.X to the patch directory,
    ## and the virtual environments created after it would stop following the patch releases
    UV_PYTHON_INSTALL_DIR=/usr/local/share/uv/python UV_PYTHON_BIN_DIR=/usr/local/bin \
      /usr/local/bin/uv python install --upgrade ${UV_PYTHON_MINORS}
  fi

else

  fxInfo "🐇 Skipped (no system-wide uv Python)"
fi


fxTitle "🦙 Ollama models update"
if [ "$OLLAMA_MODELS_UPDATE" = "1" ]; then

  if ! [ -x "$(command -v ollama)" ]; then

    fxInfo "🐇 Skipped (ollama not detected)"

  elif ! ollama list > /dev/null 2>&1; then

    fxInfo "🐇 Skipped (the ollama service is not responding)"

  else

    for OLLAMA_MODEL in $(ollama list | awk 'NR>1 {print $1}'); do

      fxInfo "Pulling ##${OLLAMA_MODEL}##..."
      OLLAMA_MODEL_ID_PRE=$(ollama list | awk -v m="$OLLAMA_MODEL" '$1 == m {print $2}')
      ollama pull "$OLLAMA_MODEL"
      OLLAMA_MODEL_ID_POST=$(ollama list | awk -v m="$OLLAMA_MODEL" '$1 == m {print $2}')

      ## if the model was actually updated while loaded in memory, unload it:
      ## the next request will then serve the new version
      if [ "$OLLAMA_MODEL_ID_PRE" != "$OLLAMA_MODEL_ID_POST" ] && ollama ps | awk 'NR>1 {print $1}' | grep -qx "$OLLAMA_MODEL"; then

        fxInfo "##${OLLAMA_MODEL}## was updated while loaded. Unloading it..."
        ollama stop "$OLLAMA_MODEL"
      fi

    done
  fi

else

  fxInfo "🐇 Skipped (disabled in config)"
fi


fxTitle "🧹 Packages cleanup (autoremove unused packages)"
apt-get autoremove -y

fxTitle "ℹ️ Current version"
lsb_release -a

if [ "$REBOOT" = "1" ]; then

  if ! [[ "$REBOOT_DELAY" =~ ^[0-9]+$ ]]; then

    fxWarning "REBOOT_DELAY must be an integer, got '${REBOOT_DELAY}': rebooting with no delay"
    REBOOT_DELAY=0
  fi

  fxTitle "🔌 Rebooting"

  if [ "$REBOOT_DELAY" -gt 0 ]; then
    fxInfo "The reboot will be scheduled ${REBOOT_DELAY} sec ahead, in background, right after this countdown"
  fi

  ## always honored, delay or not: it's the last chance to abort with CTRL+C
  fxCountdown "$REBOOT_TIMEOUT"

  if [ "$REBOOT_DELAY" -gt 0 ]; then

    ZZUPDATE_REBOOT_PIDFILE=/run/zzupdate-reboot.pid

    ## setsid: the pending reboot must outlive this script and its terminal (a closing SSH session HUPs the whole process group)
    setsid bash -c "echo \$\$ > ${ZZUPDATE_REBOOT_PIDFILE}; sleep ${REBOOT_DELAY}; reboot" > /dev/null 2>&1 &

    fxInfo "The system will reboot at $(date -d "+${REBOOT_DELAY} seconds" +'%T'): this script ends right now, the wait runs in background"
    fxMessage "To cancel it: sudo kill \$(cat ${ZZUPDATE_REBOOT_PIDFILE})"

  else

    bash -c "sleep 3; reboot"&
  fi
fi

fxEndFooter
