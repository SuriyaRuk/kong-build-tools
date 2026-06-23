#!/bin/bash

set -e

source /common.sh

ROCKS_CONFIG=$(mktemp)
echo "
rocks_trees = {
   { name = [[system]], root = [[/tmp/build/usr/local]] }
}
" > $ROCKS_CONFIG

if [[ -d /usr/local/share/lua ]]; then
  cp -R /usr/local/share/lua/ /tmp/build/usr/local/share/
fi
cp -R /tmp/build/* /

export LUAROCKS_CONFIG=$ROCKS_CONFIG
rm -rf /var/cache/luarocks/
export LUA_PATH="/usr/local/share/lua/5.1/?.lua;/usr/local/openresty/luajit/share/luajit-2.1.0-beta3/?.lua;;"
export PATH=$PATH:/usr/local/openresty/luajit/bin

/usr/local/bin/luarocks --version
/usr/local/kong/bin/openssl version || true
ldd /usr/local/openresty/nginx/sbin/nginx || true
strings /usr/local/openresty/nginx/sbin/nginx | grep rpath || true
strings /usr/local/openresty/bin/openresty | grep rpath || true
find /usr/local/kong/lib/ || true
/usr/local/openresty/bin/openresty -V || true

pushd /kong
  ROCKSPEC_VERSION=`basename /kong/kong-*.rockspec` \
    && ROCKSPEC_VERSION=${ROCKSPEC_VERSION%.*} \
    && ROCKSPEC_VERSION=${ROCKSPEC_VERSION#"kong-"}

  mkdir -p /tmp/plugin

  if [ "$SSL_PROVIDER" = "boringssl" ]; then
    sed -i 's/fips = off/fips = on/g' kong/templates/kong_defaults.lua
  fi

  install_rock() {
    local author="$1" name="$2" ver="$3"
    with_backoff /usr/local/bin/luarocks install "$name" "$ver" --server="https://luarocks.org/manifests/$author" --deps-mode none \
      CRYPTO_DIR=/usr/local/kong OPENSSL_DIR=/usr/local/kong YAML_LIBDIR=/tmp/build/usr/local/kong/lib YAML_INCDIR=/tmp/yaml EXPAT_DIR=/usr/local/kong LIBXML2_DIR=/usr/local/kong CFLAGS="-L/tmp/build/usr/local/kong/lib -Wl,-rpath,/usr/local/kong/lib -O2 -std=gnu99 -fPIC"
  }
  install_rock kikito inspect 3.1.3
  install_rock brunoos luasec 1.3.2
  install_rock lunarmodules luasocket 3.0rc1
  install_rock tieske penlight 1.14.0
  install_rock pintsized lua-resty-http 0.17.2
  install_rock thibaultcha lua-resty-jit-uuid 0.0.7
  install_rock hamish lua-ffi-zlib 0.6
  install_rock kong multipart 0.5.9
  install_rock kong version 1.0.1
  install_rock kong kong-lapis 1.16.0.1
  install_rock kong kong-pgmoon 1.16.2
  install_rock daurnimator luatz 0.4
  install_rock kong lua_system_constants 0.1.4
  install_rock gvvaughan lyaml 6.2.8
  install_rock tieske luasyslog 2.0.1
  install_rock kong lua_pack 2.0.0
  install_rock tieske binaryheap 0.4
  install_rock szensk luaxxhash 1.0.0
  install_rock xavier-wang lua-protobuf 0.5.2
  install_rock kong lua-resty-healthcheck 3.1.0
  install_rock fperrad lua-messagepack 0.5.4
  install_rock kong lua-resty-aws 1.5.4
  install_rock fffonion lua-resty-openssl 1.5.1
  install_rock kong lua-resty-gcp 0.0.13
  install_rock kong lua-resty-counter 0.2.1
  install_rock membphis lua-resty-ipmatcher 0.6.1
  install_rock fffonion lua-resty-acme 0.15.0
  install_rock bungle lua-resty-session 4.0.5
  install_rock kong lua-resty-timer-ng 0.2.7
  install_rock gvvaughan lpeg 1.1.0
  install_rock tieske lua-resty-ljsonschema 1.2.0
  install_rock bungle lua-resty-snappy 1.0
  install_rock bungle lua-resty-ada 1.1.0
  with_backoff /usr/local/bin/luarocks make kong-${ROCKSPEC_VERSION}.rockspec --deps-mode none \
    CRYPTO_DIR=/usr/local/kong OPENSSL_DIR=/usr/local/kong YAML_LIBDIR=/tmp/build/usr/local/kong/lib YAML_INCDIR=/tmp/yaml EXPAT_DIR=/usr/local/kong LIBXML2_DIR=/usr/local/kong CFLAGS="-L/tmp/build/usr/local/kong/lib -Wl,-rpath,/usr/local/kong/lib -O2 -std=gnu99 -fPIC"

  mkdir -p /tmp/build/etc/kong
  cp kong.conf.default /tmp/build/usr/local/lib/luarocks/rock*/kong/$ROCKSPEC_VERSION/
  cp kong.conf.default /tmp/build/etc/kong/kong.conf.default

  # /usr/local/kong/include is usually created by other C libraries, like openssl
  # call mkdir here to make sure it's created
  if [ -e "kong/include" ]; then
    mkdir -p /tmp/build/usr/local/kong/include
    cp -r kong/include/* /tmp/build/usr/local/kong/include/
  fi

  # circular dependency of CI: remove after https://github.com/Kong/kong-distributions/pull/791 is merged
  if [ -e "kong/pluginsocket.proto" ]; then
    cp kong/pluginsocket.proto /tmp/build/usr/local/kong/include/kong
  fi

  with_backoff curl -fsSLo /tmp/protoc.zip https://github.com/protocolbuffers/protobuf/releases/download/v3.19.0/protoc-3.19.0-linux-x86_64.zip
  unzip -o /tmp/protoc.zip -d /tmp/protoc 'include/*'
  cp -r /tmp/protoc/include/google /tmp/build/usr/local/kong/include/
popd

cp /kong/COPYRIGHT /tmp/build/usr/local/kong/
cp /kong/bin/kong /tmp/build/usr/local/bin/kong
sed -i '1s/resty/\/usr\/local\/openresty\/bin\/resty/' /tmp/build/usr/local/bin/kong
sed -i 's/\/tmp\/build//g' /tmp/build/usr/local/bin/openapi2kong || true
grep -l -I -r '\/tmp\/build' /tmp/build/
sed -i 's/\/tmp\/build//' `grep -l -I -r '\/tmp\/build' /tmp/build/`

chown -R 1000:1000 /tmp/build/*

# bytecompile if script is present (as with ee)
if test -f "/distribution/post-bytecompile.sh"; then
  /distribution/post-bytecompile.sh
fi

# add copyright manifests if script is present (as with ee)
if test -f "/distribution/post-copyright-manifests.sh"; then
  /distribution/post-copyright-manifests.sh
fi
