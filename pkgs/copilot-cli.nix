# The Copilot CLI the github-copilot-sdk wheel can talk to: SDK 1.0.35 speaks protocol 3,
# nixpkgs' newer CLI speaks 4.
# shortcut: exact pin that must track the SDK, plus a source patch and +538 MiB; if a bump
# breaks it, drop copilot first rather than chase it
{ github-copilot-cli, fetchurl }:
github-copilot-cli.overrideAttrs (old: rec {
  version = "1.0.112";
  src = fetchurl {
    url = "https://github.com/github/copilot-cli/releases/download/v${version}/github-copilot-${version}-linux-x64.tgz";
    hash = "sha256-ydyrndNN1TZjzuAE5iinmVORVYUPzU22qpTiYVsM4Vc=";
  };
})
