{
  config,
  pkgs,
  lib,
  ...
}:
let
  tools = {
    claude = pkgs.claude-code;
    opencode = pkgs.opencode;
    codex = pkgs.codex;
  };

  toolNames = lib.attrNames tools;

  # Common dev tooling available inside the sandbox so the AI CLIs can use git,
  # shell out, run linters/tests, etc.
  pathPkgs = with pkgs; [
    coreutils
    gnused
    gawk
    gnugrep
    findutils
    diffutils
    git
    nodejs
    jq
    ripgrep
    fd
    bash
    gcc
    nix
  ];

  # Networking debug tools; separate so they can be dropped in easily
  netPkgs = with pkgs; [
    iproute2
    iputils
    tcpdump
    traceroute
    mtr
    curl
    nmap
    bind
    netcat-gnu
    dnsutils
    lsof
    iptables
  ];

  pathPkgsAll = pathPkgs ++ netPkgs;

  sandboxPath = lib.concatStringsSep ":" (map (p: "${p}/bin") pathPkgsAll);

  configDirs = [
    "/home/lgian/.claude"
    "/home/lgian/.config/opencode"
    "/home/lgian/.local/share/opencode"
    "/home/lgian/.codex"
    "/home/lgian/.config/codex"
  ];

  # `--bind <src> <src>` pairs, one per config dir, emitted as literal strings
  configBinds = lib.concatMapStringsSep " " (d: "--bind \"${d}\" \"${d}\"") configDirs;

  # resolve each tool to its store binary; used at runtime via bash case
  toolCase = lib.concatStringsSep "\n    " (
    map (name: "${name}) exe=\"${tools.${name}}/bin/${name}\" ;;") toolNames
  );

  clbox = pkgs.writeShellScriptBin "clbox" ''
    set -euo pipefail

    usage() {
      echo "usage: clbox [${lib.concatStringsSep "|" toolNames}|shell] [args...]"
      echo "       (no tool defaults to ${config.bwrap.defaultTool})"
      echo "       'shell' drops into a bash inside the sandbox to verify binds"
      echo "       binds the current directory; <repo>/.git is read-only"
      exit 1
    }

    tool="${config.bwrap.defaultTool}"
    shell=0
    if [ $# -gt 0 ]; then
      case "$1" in
        claude) tool="claude" ;;
        codex) tool="codex" ;;
        opencode) tool="opencode" ;;
        shell) shell=1 ;;
        -h|--help|help) usage ;;
        *) usage ;;
      esac
      shift
    fi

    target="$PWD"
    if [ ! -d "$target" ]; then
      echo "clbox: $target is not a directory" >&2
      exit 1
    fi

    for d in ${builtins.concatStringsSep " " configDirs}; do
      mkdir -p "$d"
    done

    exe=""
    case "$tool" in
      ${toolCase}
    esac
    if [ -z "$exe" ]; then
      echo "clbox: unknown tool '$tool'" >&2
      exit 1
    fi

    args=(
      --die-with-parent
      --tmpfs "$HOME"
      ${configBinds}
      --bind "$target" "$target"
    )

    if [ -d "$target/.git" ]; then
      args+=(--ro-bind "$target/.git" "$target/.git")
    fi

    args+=(
      --proc /proc
      --dev /dev
      --ro-bind /etc/hosts /etc/hosts
      --ro-bind /etc/resolv.conf /etc/resolv.conf
      --ro-bind /etc/nsswitch.conf /etc/nsswitch.conf
      --ro-bind /etc/ssl /etc/ssl
      --ro-bind /etc/static /etc/static
      --ro-bind /etc/passwd /etc/passwd
      --ro-bind /etc/group /etc/group
      --ro-bind /nix/store /nix/store
      --setenv PATH '${sandboxPath}'
      --chdir "$target"
    )

    exec ${pkgs.bubblewrap}/bin/bwrap "''${args[@]}" \
      -- $([ "$shell" = 1 ] && echo "${pkgs.bash}/bin/bash" || echo "$exe") "$@"
  '';
in
{
  options.bwrap = {
    enable = lib.mkEnableOption "clbox bubblewrap sandbox";
    defaultTool = lib.mkOption {
      type = lib.types.enum toolNames;
      default = "claude";
    };
  };

  config = lib.mkIf config.bwrap.enable {
    home.packages = [
      pkgs.bubblewrap
      clbox
    ]
    ++ (map (name: tools.${name}) toolNames);
  };
}
