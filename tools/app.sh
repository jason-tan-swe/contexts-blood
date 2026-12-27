#!/usr/bin/env bash
# Builds, signs, installs and removes the app. Needs a Mac.
#
#     app.sh certificate   once, before the first install: makes the certificate that the app is signed with
#     app.sh build         build/contexts-blood.app
#     app.sh install       builds it, puts it in /Applications and opens it
#     app.sh remove        quits it, and takes it and its permission off this Mac
#
# macOS remembers the permission by the app's signature. With the certificate every build has the same one.
# Without it, each build looks like a new app and has to be allowed again.
set -euo pipefail
cd "$(dirname -- "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
name=contexts-blood
app="build/$name.app"
installed="/Applications/$name.app"
# Where the certificate is kept. The checks use a keychain of their own.
keychain="${KEYCHAIN:-login.keychain-db}"

# The certificate's fingerprint, or nothing. No one else trusts it, which is fine for signing.
certificate() { security find-identity -p codesigning "$keychain" | awk -v name="\"$name\"" '$3 == name { print $2; exit }'; }

make_certificate() {
    if [ -n "$(certificate)" ]; then echo "There is one already."; return; fi
    local folder
    folder=$(mktemp -d)
    # shellcheck disable=SC2064
    trap "rm -rf '$folder'" EXIT
    cat > "$folder/config" <<CONFIG
[req]
distinguished_name = name
x509_extensions = signing
prompt = no
[name]
CN = $name
[signing]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONFIG
    # macOS's own openssl, because the keychain can't read what newer ones write.
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 7300 -config "$folder/config" \
        -keyout "$folder/key.pem" -out "$folder/certificate.pem" 2> /dev/null
    /usr/bin/openssl pkcs12 -export -name "$name" -passout pass:once \
        -inkey "$folder/key.pem" -in "$folder/certificate.pem" -out "$folder/both.p12"
    # Only codesign may use the key without asking.
    security import "$folder/both.p12" -k "$keychain" -P once -T /usr/bin/codesign
    [ -n "$(certificate)" ] || { echo "The certificate didn't arrive in the keychain." >&2; exit 1; }
}

build() {
    mkdir -p build
    blood build app.main --release -o "build/$name-release"
    blood build mac.guard.main --release -o "build/$name-guard-release"
    rm -rf "$app"
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
    cp app/bundle/Info.plist "$app/Contents/Info.plist"
    cp app/bundle/icon.icns "$app/Contents/Resources/icon.icns"
    cp "build/$name-release" "$app/Contents/MacOS/$name"
    cp "build/$name-guard-release" "$app/Contents/MacOS/$name-guard"
    local signer
    signer=$(certificate)
    if [ -z "$signer" ]; then
        echo "No certificate yet, so macOS will ask for the permission again after every build. See: tools/app.sh certificate" >&2
        signer=-
    fi
    codesign --force --sign "$signer" --keychain "$keychain" --identifier "local.$name.guard" "$app/Contents/MacOS/$name-guard"
    codesign --force --sign "$signer" --keychain "$keychain" "$app"
    codesign --verify --strict --deep "$app"
}

quit() {
    pkill -x "$name" || return 0
    for _ in $(seq 50); do
        pgrep -x "$name" > /dev/null || return 0
        sleep 0.1
    done
    pkill -9 -x "$name" || true
}

case "${1:-}" in
    certificate) make_certificate ;;
    build) build ;;
    install)
        build
        quit
        rm -rf "$installed"
        ditto "$app" "$installed"
        open "$installed"
        ;;
    remove)
        quit
        if [ -d "$installed" ]; then
            "$installed/Contents/MacOS/$name-guard" --restore || true
            # Before the app goes, because macOS looks its identifier up.
            forgotten=yes
            tccutil reset Accessibility "local.$name" || forgotten=no
            rm -rf "$installed"
            if [ $forgotten = no ]; then
                echo "macOS didn't take the permission back. Take $name off the list in System Settings, Privacy & Security." >&2
                exit 1
            fi
        fi
        echo "Removed. The certificate and ~/Library/Application Support/$name are still there."
        echo "If it still shows in System Settings, General, Login Items, take it off that list."
        ;;
    *) sed -n '2,7s/^# \{0,1\}//p' "$0" >&2; exit 64 ;;
esac
