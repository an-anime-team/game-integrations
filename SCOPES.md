# List of resources and their priveleges

## Games

| # | Hash                         | Name                                         |
| - | ---------------------------- | -------------------------------------------- |
| 1 | `5kg1zbbmf8m6x2sg7mpp0qkrfn` | [NIKKE v0.3.1](games/nikke/integration.luau) |
| 2 | `4mdiyd3iqcs820gnvi1qpqkhk9` | [Silver Palace v0.2.1](games/silver-palace/integration.luau) |

1. Current NIKKE integration uses "fake game installation" trick. Instead of
   handling game itself, it downloads official launcher to prepared wine prefix
   and asks user to perform game installation through the launcher. Thus it
   requires `process_api` to run the official installer.
2. Silver Palace integration needs `process_api` as a fallback to the
   `fs.symlink` call on older launchers.

## Packages

| # | Hash                         | Name                                                            |
| - | ---------------------------- | --------------------------------------------------------------- |
| 1 | `436jznvxxrw1hxlh0y8wrlf9aa` | [components/wine v0.1.3](packages/components/wine.luau)         |
| 2 | `272gbggpb7qs4gr9sk0nz5bp57` | [umu-launcher v0.2.3](packages/umu-launcher/umu-launcher.luau)  |
| 2 | `4hyyfrs6grlvnx1jw5hg4dp5aj` | [umu-launcher v0.2.4](packages/umu-launcher/umu-launcher.luau)  |
| 3 | `5gnxv6ax1nnsq9v0zi7rq9z6cl` | [sophon-tools v0.2.11](packages/sophon-tools/sophon-tools.luau) |
| 3 | `2079d9yrwm17y1bhkvigxyhfdc` | [sophon-tools v0.2.12](packages/sophon-tools/sophon-tools.luau) |

1. `components/wine` requires `process_api` to run downloaded wine binary
   to create wine prefix (`wine wineboot -u`).
2. umu-launcher bindings library requires `process_api` to run `wineboot -u`
   command using `umu-run` binary to create proton prefix. The binary is
   verified every time before execution using the `verifier` library.
3. sophon-tools bindings library requires `process_api` to operate external
   `sophon-tools` CLI tool. The binary is verified every time before execution
   using the `verifier` library.
