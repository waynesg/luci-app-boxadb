include $(TOPDIR)/rules.mk

PKG_NAME:=boxadb
PKG_VERSION:=0.1.11
PKG_RELEASE:=1

PKG_LICENSE:=MIT
PKG_LICENSE_FILE:=../LICENSE
PKG_MAINTAINER:=wukongdaily

include $(INCLUDE_DIR)/package.mk

# This is a files-only package: the binary and Node sidecar are shipped in
# ./files, there is no upstream source tarball and no Makefile in PKG_BUILD_DIR.
# Suppress the buildroot defaults that would run `make -C $(PKG_BUILD_DIR)`.
Build/Prepare=
Build/Configure=
Build/Compile=

define Package/boxadb
  SECTION:=net
  CATEGORY:=Network
  SUBMENU:=Web Servers/Proxies
  TITLE:=BoxADB bridge - web ADB toolbox for TV boxes
  URL:=https://github.com/wukongdaily/boxadb
  DEPENDS:=+node
endef

define Package/boxadb/description
  Web-based ADB assistant for Android TV / TV boxes (self-hosted).
  Contains the prebuilt static binary and the Node.js sidecar scripts
  required for wireless debugging pairing.
endef

define Package/boxadb/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/boxadb-bridge $(1)/usr/bin/boxadb-bridge
	$(INSTALL_DIR) $(1)/usr/share/boxadb/pair
	$(INSTALL_DATA) ./files/pair/*.js $(1)/usr/share/boxadb/pair/
	$(INSTALL_BIN) ./files/boxadb-watchdog.sh $(1)/usr/share/boxadb/pair/boxadb-watchdog.sh
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/boxadb.config $(1)/etc/config/boxadb
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/boxadb.init $(1)/etc/init.d/boxadb
endef

$(eval $(call BuildPackage,boxadb))
