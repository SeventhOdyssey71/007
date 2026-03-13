# Agent007

Financial primitives for autonomous AI agents on Sui, built with [OpenZeppelin Contracts for Sui](https://github.com/OpenZeppelin/openzeppelin-contracts-sui).

## Modules

| Module        | Description                                                                                                                                                                                  |
| ------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **vault**     | Share-based vault (ERC-4626 style) with virtual offset defense against share inflation attacks. Supports performance fees on yield, deposit caps, and pause functionality.                   |
| **exchange**  | Constant-product AMM with configurable swap fees, LP receipt management (mint, burn, split, merge), and a time-weighted average price (TWAP) oracle.                                         |
| **armory**    | Flash loan provider using the hot-potato receipt pattern. Borrowed funds must be repaid with fee within the same programmable transaction block.                                             |
| **war_chest** | Programmable treasury for AI agents. Supports per-transaction limits, per-epoch rate limits, agent keys with individual budgets, and freeze/revoke controls.                                 |
| **pipeline**  | Linear payment streaming with continuous vesting over a time window. Recipients claim at any point. Senders can cancel, returning only unvested funds.                                       |
| **dead_drop** | Milestone-based escrow. A principal deposits funds with a percentage-based milestone schedule. Funds unlock as milestones are approved. Unreleased funds are reclaimable after the deadline. |
| **syndicate** | Revenue splitter that distributes incoming tokens proportionally among configured recipients using basis-point shares. Last recipient absorbs rounding dust.                                 |

## Dependencies

- [openzeppelin_math](https://github.com/OpenZeppelin/openzeppelin-contracts-sui) -- safe `mul_div` with rounding control, `u128::sqrt`
- [openzeppelin_access](https://github.com/OpenZeppelin/openzeppelin-contracts-sui) -- access control primitives

## Build

```bash
sui move build
```

## Test

```bash
sui move test
```

## Testnet

Published on Sui Testnet:

```
Package:  0x780a3fbabee33e95c26d481a32d5cbca546e316be3ff2ef6d0a0419477c2f777
```
