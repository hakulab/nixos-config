# ==================================================================================================
# Backup Helpers
# ==================================================================================================

{
  lib,
}:

let
  defaultRetention = {
    daily = 7;
    weekly = 4;
    monthly = 6;
  };

  mkPruneOpts =
    {
      daily ? defaultRetention.daily,
      weekly ? defaultRetention.weekly,
      monthly ? defaultRetention.monthly,
    }:
    lib.cli.toCommandLineGNU { } {
      keep-daily = daily;
      keep-weekly = weekly;
      keep-monthly = monthly;
    };

  defaultPruneOpts = mkPruneOpts { };
in
{
  inherit
    defaultPruneOpts
    defaultRetention
    mkPruneOpts
    ;
}
