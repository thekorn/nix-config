{pkgs, ...}: {
  home.packages = with pkgs; [
    fd
    curl
    less
    nodejs_26
    awscli2
    jq
    htop
    httpie
    mkcert
    mongosh
    mongodb-tools
    alejandra
    nixd
    ffmpeg
    lcov
    wget
    git-lfs

    unar
    ktlint
    aria2

    firefox-bin-unwrapped

    flutter
    fvm
    cocoapods
    nss
    nil

    llm-agents.grok
    llm-agents.opencode

    glab
    gh
    llm-agents.codegraph

    devenv
    swiftformat
  ];
}
