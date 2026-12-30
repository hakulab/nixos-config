# ==================================================================================================
# Server Inventory
# ==================================================================================================

let
  keys = import ./keys.nix;
  ssh = import ./ssh.nix;
in
{
  tw-1 = {
    inherit (ssh) port;
    name = "tw-1";
    displayName = "GCP-TW-1";
    provider = "GCP";
    hostKey = keys.hosts.tw-1;
    isBuilder = false;
    iap = {
      project = "hakula-infra";
      zone = "asia-east1-b";
    };
  };

  us-1 = {
    ip = "148.135.55.79";
    inherit (ssh) port;
    name = "us-1";
    displayName = "CloudCone-US-1";
    provider = "CloudCone";
    hostKey = keys.hosts.us-1;
    proxyLevel = "user";
    isBuilder = false;
  };

  us-2 = {
    inherit (ssh) port;
    name = "us-2";
    displayName = "GCP-US-2";
    provider = "GCP";
    hostKey = keys.hosts.us-2;
    isBuilder = false;
    iap = {
      project = "hakula-infra";
      zone = "us-west1-b";
    };
  };

  us-3 = {
    inherit (ssh) port;
    name = "us-3";
    displayName = "GCP-US-3";
    provider = "GCP";
    hostKey = keys.hosts.us-3;
    enableDevToolchains = true;
    isBuilder = true;
    onDemand = true;
    maxJobs = 8;
    speedFactor = 4;
    iap = {
      project = "hakula-infra";
      zone = "us-west1-b";
    };
  };

  us-4 = {
    ip = "64.186.235.130";
    inherit (ssh) port;
    name = "us-4";
    displayName = "DMIT-US-4";
    provider = "DMIT";
    hostKey = keys.hosts.us-4;
    proxyLevel = "admin";
    isBuilder = false;
  };
}
