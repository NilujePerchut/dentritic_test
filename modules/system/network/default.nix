{moduleWithSystem, ...}: {
  flake.nixosModules.network = moduleWithSystem ({pkgs, ...}: {config, lib, ...}: {
    networking = {
      networkmanager = {
        enable = true;
        dns = "none";
        plugins = with pkgs; [
          networkmanager-openvpn
          networkmanager-openconnect
        ];
      };
      nameservers = [
       "1.1.1.1"
       "8.8.8.8"
      ];
      firewall.enable = lib.mkDefault false;
      wireguard.enable = true;
    };

    environment.systemPackages = with pkgs; [
      networkmanagerapplet
      wirelesstools
      openconnect
      gpclient
      gpauth
    ];

    programs.nm-applet.enable = lib.mkDefault false;

    services.unbound.enable = true;
    systemd.services.NetworkManager-wait-online.enable = false;
  });
}
