{
  mobile-nixos,
  fetchFromGitea,
  fetchpatch,
  stdenv,
  buildPackages,
  ...
}:

let
  # Rust toolchain for CONFIG_RUST (7.4 has only the Rust binder driver,
  # which Waydroid needs). Kconfig probes rustc/bindgen/RUST_LIB_SRC both
  # when the config is made and again in the kernel build's oldconfig;
  # without them it silently drops RUST and the binder with it. Same
  # wiring as nixpkgs' kernel/build.nix.
  rustTools = [
    buildPackages.rustc-unwrapped
    buildPackages.rust-bindgen-unwrapped
  ];
  rustLibSrc = buildPackages.rustPlatform.rustLibSrc;

  # sdm845-linus (7.4-rc3). The final kernel.release has no "-sdm845" suffix
  # (the build checks modDirVersion against it).
  version = "7.4.0-rc3";

  kernelSrc = fetchFromGitea {
    domain = "codeberg.org";
    owner = "sdm845";
    repo = "linux";
    rev = "9d9c6b9f92ec0cd90290544fefb2ce9106765b7f"; # branch sdm845-linus, 2026-09-02
    hash = "sha256-r48PDv5R7Kex+M36KQR8kj/cJg9Xf+tQ6Vzy6mX54Y0=";
  };

  configfile = stdenv.mkDerivation {
    name = "sdm845-kernel-config";
    src = kernelSrc;

    # Host tools (fixdep, kconfig) need a compiler for the build platform. In a
    # cross set buildPackages.gcc is the *cross* gcc, so add the native one.
    depsBuildBuild = [ buildPackages.stdenv.cc ];

    nativeBuildInputs = [
      buildPackages.gnumake
      buildPackages.gcc
      buildPackages.bc
      buildPackages.bison
      buildPackages.flex
      buildPackages.perl
      buildPackages.python3
    ] ++ rustTools;

    env.RUST_LIB_SRC = rustLibSrc;

    buildPhase = ''
            export ARCH=arm64
            # Kconfig probes $CC for options: probe the target compiler.
            # Empty prefix on a native (or emulated) build.
            export CROSS_COMPILE=${stdenv.cc.targetPrefix}
            export KCONFIG_CONFIG=$PWD/.config

            # Start with defconfig
            make defconfig

            # Merge sdm845.config fragment if it exists
            if [ -f arch/arm64/configs/sdm845.config ]; then
              scripts/kconfig/merge_config.sh -m .config arch/arm64/configs/sdm845.config
            fi

            # Add essential NixOS required kernel options
            cat >> .config <<EOF
      # NixOS required options
      CONFIG_DEVTMPFS=y
      CONFIG_CGROUPS=y
      CONFIG_INOTIFY_USER=y
      CONFIG_SIGNALFD=y
      CONFIG_TIMERFD=y
      CONFIG_EPOLL=y
      CONFIG_NET=y
      CONFIG_SYSFS=y
      CONFIG_PROC_FS=y
      CONFIG_FHANDLE=y
      CONFIG_CRYPTO_HMAC=y
      CONFIG_CRYPTO_SHA256=y
      CONFIG_CRYPTO_USER_API_HASH=y
      CONFIG_TMPFS_POSIX_ACL=y
      CONFIG_TMPFS_XATTR=y
      CONFIG_SECCOMP=y
      CONFIG_TMPFS=y
      CONFIG_BLK_DEV_INITRD=y
      CONFIG_BINFMT_ELF=y
      CONFIG_UNIX=y

      # Networking and netfilter
      CONFIG_XFRM=y
      CONFIG_XFRM_ALGO=y
      CONFIG_XFRM_USER=y
      CONFIG_NF_CONNTRACK=y
      CONFIG_NF_CONNTRACK_ZONES=y
      CONFIG_NF_CONNTRACK_TIMEOUT=y
      CONFIG_NF_CONNTRACK_TIMESTAMP=y
      CONFIG_NF_CONNTRACK_BRIDGE=y
      CONFIG_NF_CT_NETLINK=y
      CONFIG_NF_TABLES=y
      CONFIG_NF_TABLES_ARP=y
      CONFIG_NF_TABLES_NETDEV=y
      CONFIG_NF_DUP_NETDEV=y
      CONFIG_NF_TPROXY_IPV4=y
      CONFIG_NETFILTER_NETLINK=y
      CONFIG_NETFILTER_NETLINK_GLUE_CT=y
      CONFIG_NETFILTER_NETLINK_LOG=y
      CONFIG_NETFILTER_NETLINK_QUEUE=y
      CONFIG_NETFILTER_XTABLES=y
      CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y
      CONFIG_NETFILTER_XT_MATCH_BPF=y
      CONFIG_NETFILTER_XT_MATCH_CGROUP=y
      CONFIG_NETFILTER_XT_MATCH_CLUSTER=y
      CONFIG_NETFILTER_XT_MATCH_COMMENT=y
      CONFIG_NETFILTER_XT_MATCH_CONNBYTES=y
      CONFIG_NETFILTER_XT_MATCH_CONNLABEL=y
      CONFIG_NETFILTER_XT_MATCH_CONNLIMIT=y
      CONFIG_NETFILTER_XT_MATCH_CONNMARK=y
      CONFIG_NETFILTER_XT_MATCH_CONNTRACK=y
      CONFIG_NETFILTER_XT_MATCH_CPU=y
      CONFIG_NETFILTER_XT_MATCH_DCCP=y
      CONFIG_NETFILTER_XT_MATCH_DEVGROUP=y
      CONFIG_NETFILTER_XT_MATCH_DSCP=y
      CONFIG_NETFILTER_XT_MATCH_ECN=y
      CONFIG_NETFILTER_XT_MATCH_ESP=y
      CONFIG_NETFILTER_XT_MATCH_HELPER=y
      CONFIG_NETFILTER_XT_MATCH_HL=y
      CONFIG_NETFILTER_XT_MATCH_IPCOMP=y
      CONFIG_NETFILTER_XT_MATCH_IPRANGE=y
      CONFIG_NETFILTER_XT_MATCH_L2TP=y
      CONFIG_NETFILTER_XT_MATCH_LENGTH=y
      CONFIG_NETFILTER_XT_MATCH_LIMIT=y
      CONFIG_NETFILTER_XT_MATCH_MAC=y
      CONFIG_NETFILTER_XT_MATCH_MARK=y
      CONFIG_NETFILTER_XT_MATCH_MULTIPORT=y
      CONFIG_NETFILTER_XT_MATCH_NFACCT=y
      CONFIG_NETFILTER_XT_MATCH_OSF=y
      CONFIG_NETFILTER_XT_MATCH_OWNER=y
      CONFIG_NETFILTER_XT_MATCH_PKTTYPE=y
      CONFIG_NETFILTER_XT_MATCH_POLICY=y
      CONFIG_NETFILTER_XT_MATCH_QUOTA=y
      CONFIG_NETFILTER_XT_MATCH_RATEEST=y
      CONFIG_NETFILTER_XT_MATCH_REALM=y
      CONFIG_NETFILTER_XT_MATCH_RECENT=y
      CONFIG_NETFILTER_XT_MATCH_SCTP=y
      CONFIG_NETFILTER_XT_MATCH_STATE=y
      CONFIG_NETFILTER_XT_MATCH_STATISTIC=y
      CONFIG_NETFILTER_XT_MATCH_STRING=y
      CONFIG_NETFILTER_XT_MATCH_TCPMSS=y
      CONFIG_NETFILTER_XT_MATCH_TIME=y
      CONFIG_NETFILTER_XT_MATCH_U32=y
      CONFIG_NETFILTER_XT_TARGET_CT=y
      CONFIG_NETFILTER_XT_TARGET_NFLOG=y
      CONFIG_NFT_COMPAT=y
      CONFIG_NFT_CONNLIMIT=y
      CONFIG_NFT_CT=y
      CONFIG_NFT_DUP_NETDEV=y
      CONFIG_NFT_FWD_NETDEV=y
      CONFIG_NFT_HASH=y
      CONFIG_NFT_LIMIT=y
      CONFIG_NFT_LOG=y
      CONFIG_NFT_MASQ=y
      CONFIG_NFT_NAT=y
      CONFIG_NFT_NUMGEN=y
      CONFIG_NFT_OSF=y
      CONFIG_NFT_QUOTA=y
      CONFIG_NFT_REDIR=y
      CONFIG_NFT_SYNPROXY=y
      CONFIG_NFT_TUNNEL=y
      CONFIG_IP_NF_IPTABLES=y
      CONFIG_IP_NF_RAW=y

      # HID sensors
      CONFIG_HID_SENSOR_HUB=y
      CONFIG_HID_SENSOR_IIO_COMMON=y
      CONFIG_HID_SENSOR_ACCEL_3D=y
      CONFIG_HID_SENSOR_ALS=y
      CONFIG_HID_SENSOR_GYRO_3D=y
      CONFIG_HID_SENSOR_MAGNETOMETER_3D=y
      CONFIG_HID_SENSOR_INCLINOMETER_3D=y
      CONFIG_HID_SENSOR_DEVICE_ROTATION=y
      CONFIG_HID_SENSOR_HUMIDITY=y
      CONFIG_HID_SENSOR_TEMP=y
      CONFIG_HID_SENSOR_CUSTOM_INTEL_HINGE=y
      CONFIG_HID_SENSOR_PRESS=y
      CONFIG_HID_SENSOR_PROX=y

      CONFIG_GPIO_SHARED_PROXY=y

      # Display/GPU/video clock controllers must be built in: as modules (the
      # 7.4 default) they load from the rootfs after the 10 s deferred-probe
      # timeout, so arm-smmu 5040000 and msm-mdss fail with -110 and there is
      # no /dev/dri. Built in on 6.19, where the display worked.
      CONFIG_SDM_GPUCC_845=y
      CONFIG_SDM_DISPCC_845=y
      CONFIG_SDM_VIDEOCC_845=y

      # Game/drone controllers over USB-OTG and Bluetooth. Dropped from the 7.4
      # defconfig; generic HID alone misses joydev, xpad, uhid (BLE HID) and
      # the vendor drivers (rumble, LEDs, gyro, Joy-Con pairing).
      CONFIG_INPUT_JOYSTICK=y
      CONFIG_JOYSTICK_XPAD=m
      CONFIG_JOYSTICK_XPAD_FF=y
      CONFIG_INPUT_JOYDEV=m
      CONFIG_UHID=m
      CONFIG_HID_SONY=m
      CONFIG_SONY_FF=y
      CONFIG_HID_PLAYSTATION=m
      CONFIG_PLAYSTATION_FF=y
      CONFIG_HID_NINTENDO=m
      CONFIG_NINTENDO_FF=y
      CONFIG_HID_STEAM=m
      CONFIG_HID_MICROSOFT=m
      CONFIG_HID_LOGITECH=m
      CONFIG_HID_LOGITECH_DJ=m
      CONFIG_HID_LOGITECH_HIDPP=m

      # Waydroid. 7.4 removed the C binder; the Rust one is built in only
      # and always includes binderfs. No devices at boot: waydroid mounts
      # binderfs and allocates binder/vndbinder/hwbinder itself. Android
      # 11+ images use memfd (MEMFD_CREATE=y) instead of ashmem. PSI,
      # BRIDGE, VETH, namespaces and cgroups were already on.
      CONFIG_RUST=y
      CONFIG_ANDROID_BINDER_IPC_RUST=y
      CONFIG_ANDROID_BINDER_DEVICES=""
      # waydroid-net.sh prefers iptables-legacy when it is on PATH (it is, in
      # nixpkgs' iptables): NAT for the container (MASQUERADE), DHCP/DNS
      # ACCEPTs (filter) and the DHCP checksum fix (mangle, CHECKSUM). The
      # targets also serve iptables-nft through NFT_COMPAT.
      CONFIG_NETFILTER_XTABLES_LEGACY=y
      CONFIG_IP_NF_IPTABLES_LEGACY=y
      CONFIG_IP_NF_FILTER=y
      CONFIG_IP_NF_NAT=y
      CONFIG_IP_NF_MANGLE=y
      CONFIG_IP6_NF_IPTABLES=y
      CONFIG_IP6_NF_IPTABLES_LEGACY=y
      CONFIG_IP6_NF_FILTER=y
      CONFIG_IP6_NF_NAT=y
      CONFIG_IP6_NF_MANGLE=y
      CONFIG_NETFILTER_XT_NAT=y
      CONFIG_NETFILTER_XT_TARGET_MASQUERADE=y
      CONFIG_NETFILTER_XT_TARGET_CHECKSUM=y

      # Suspend testing: /sys/power/pm_test walks the suspend path without
      # sleeping (a crash there costs a Power+VolUp), and
      # /sys/power/pm_wakeup_irq tells what woke the phone.
      CONFIG_PM_DEBUG=y
      CONFIG_PM_SLEEP_DEBUG=y

      # Disable LOCALVERSION_AUTO to make modDirVersion predictable
      CONFIG_LOCALVERSION_AUTO=n
      EOF

            # Run olddefconfig to resolve dependencies
            make olddefconfig

            cp .config config
    '';

    installPhase = ''
      cp config $out
    '';
  };
in

mobile-nixos.kernel-builder {
  inherit version;
  configfile = configfile;
  src = kernelSrc;

  patches = [
    # OTG VBUS from sdm845-next, in dependency order:
    ./0001-regulator-qcom_usb_vbus-Add-support-for-pmi8998.patch          # 8f646712
    ./0002-arm64-dts-qcom-pmi8998-Add-node-for-PMIC-VBUS-booster.patch    # 58270b11
    ./0003-arm64-dts-qcom-sdm845-oneplus-Enable-vbus-support.patch       # a1ad302f
    ./0004-wip-enable-OTG-vbus.patch # 5f71fe8e: dual power role + vbus-supply
    # A power key press that wakes the phone was reported twice.
    ./0005-Input-pm8941-pwrkey-drop-repeated-release-after-wake.patch
    # Venus encoder on 7.4: no frames out, then a firmware fault at EOS.
    ./0006-media-venus-venc-size-input-buffers-to-firmware-requirement.patch
    ./0007-media-venus-venc-signal-EOS-with-a-real-buffer.patch
    # Speakerphone during a call: the voice session follows a port change.
    ./0008-ASoC-qdsp6-q6voice-move-a-running-call-to-a-new-port.patch
    # Venus encoder: let the device cap the frame size (encodes above 720p stall).
    ./0009-media-venus-venc-optional-ceiling-on-the-input-frame-size.patch
    # Microphone: capture records zeros without the codec MCLK (fanzu8,
    # github.com/fanzu8/pmos-device-fixes, verified on 6.16.7).
    ./0010-ASoC-codecs-wcd934x-enable-MCLK-for-the-capture-path.patch
    # Front and second rear camera: analogue gain capped at ~1.9x (code 480).
    ./0011-media-i2c-imx371-imx376-allow-analogue-gain-up-to-16x.patch
    # Main camera: 47 black lines at 720p (no vertical blanking on C-PHY).
    ./0012-media-i2c-imx519-enforce-a-minimum-vertical-blanking.patch
    # Main camera: 30 fps default at 1080p/720p, so AGC may expose to 1/30 s.
    ./0013-media-i2c-imx519-default-the-C-PHY-1080p-and-720p-modes-to-30-fps.patch
    # Front camera: dot lattice from uncorrected phase-detection pixels.
    ./0014-media-i2c-imx371-enable-mapped-couplet-correction.patch
    # Calls: silent downlink; v2/v3 CVP session selectable at runtime.
    ./0015-ASoC-qdsp6-q6voice-choose-the-CVP-session-version-at-runtime.patch
    # Front camera: 2304x1728 2x2 binned full-FOV mode (quad Bayer sensor;
    # the full mode needs a remosaic we don't have). Stock register values.
    ./0016-media-i2c-imx371-add-a-2x2-binned-full-field-of-view-mode.patch
    # Cameras: a failed stream start left VFE/CSID/CSIPHY marked streaming,
    # so the next start got no frames.
    ./0017-media-qcom-camss-stop-the-started-subdevs-when-a-stream-fails-to-start.patch
    # Main camera: 25-50% of the streams started after a power cycle stop
    # after 0-4 frames ("no image"); 0% when kept powered. Supplies settle
    # and a software reset after power up.
    ./0018-media-i2c-imx519-let-the-supplies-settle-and-reset-after-power-up.patch
    # WCN3990: clear TX beamforming before bringing the vdev down.
    ./0019-ath10k-reset-txbf-before-vdev-down.patch
  ];

  nativeBuildInputs = [ buildPackages.python3 buildPackages.zstd buildPackages.kmod ] ++ rustTools;

  RUST_LIB_SRC = rustLibSrc;
  # Keep the Rust source path out of the binary (no false runtime reference).
  KRUSTFLAGS = "--remap-path-prefix ${rustLibSrc}=/";

  # Skip "install" (zinstall for boot files) but keep modules_install (runs depmod)
  installTargets = [ "modules_install" ];

  postInstall = ''
    # Manually copy the kernel image
    echo ":: Installing Image.gz kernel"
    cp -v "$buildRoot/arch/arm64/boot/Image.gz" "$out/Image.gz"

    # Create symlink for compatibility
    ln -sv Image.gz "$out/vmlinuz" || true

    # Explicitly run depmod to generate modules.dep, modules.alias, etc.
    # Cross-compilation causes make modules_install's depmod to silently fail.
    echo ":: Running depmod to generate module dependency files"
    depmod -b "$out" -F "$buildRoot/System.map" "${version}"
  '';

  isModular = true;
  modDirVersion = version;
  isCompressed = "gz";
}
