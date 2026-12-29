{pkgs, ...}: {
  imports = [
    ./mise
  ];
  home.packages = with pkgs; [
    wrk
    direnv
  ];
}
