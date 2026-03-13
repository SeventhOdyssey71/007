# CLAUDE.md

Instructions for AI assistants working on this codebase.

## Project Overview

**Agent007**: Financial primitives for autonomous AI agents on Sui, built with OpenZeppelin Contracts for Sui.

Seven Move modules providing vault, AMM, flash loans, treasury, streaming, escrow, and revenue splitting.

## Directory Structure

```
agent007/
├── sources/       # Move smart contracts (7 modules)
├── tests/         # Move tests (107 tests, 97% coverage)
├── Move.toml      # Package manifest
└── Move.lock      # Dependency lock (generated)
```

## Commands

```bash
sui move build                                # Compile
sui move test                                 # Run all tests
sui move test --filter <name>                 # Run specific test
sui move test --coverage                      # Run with coverage
sui move coverage summary --test              # Show coverage summary
```

## Module Map

| Module | File | Purpose |
|---|---|---|
| vault | `sources/vault.move` | ERC-4626 share vault with virtual offset, yield fees, deposit caps |
| exchange | `sources/exchange.move` | Constant-product AMM, TWAP oracle, LP receipts |
| armory | `sources/armory.move` | Flash loans with hot-potato receipt pattern |
| war_chest | `sources/war_chest.move` | Agent treasury with budgets, rate limits, freeze/revoke |
| pipeline | `sources/pipeline.move` | Linear payment streaming with cancel support |
| dead_drop | `sources/dead_drop.move` | Milestone escrow with deadline reclaim |
| syndicate | `sources/syndicate.move` | BPS-based revenue splitting |

## Code Conventions

- Sui Move edition 2024 with dot-call syntax
- Use `openzeppelin_math::u64::mul_div` for safe arithmetic with rounding control
- Fee rounding: round UP in favor of protocol (use `rounding::up()`)
- Share/asset conversion rounding: round DOWN for deposits, UP for withdrawals
- Hot-potato pattern for atomicity (no abilities on receipt structs)
- Error constants as `const E<Name>: u64 = N`
- Parameter order: `&mut self`, `&self`, shared objects, capabilities, pure values, `&mut TxContext`

## Testing Patterns

- Use `sui::test_scenario` for multi-transaction tests
- When testing with two shared objects of the same type, use `take_shared` twice in the same tx (non-deterministic ordering) or create-then-take pattern
- Use `#[expected_failure(abort_code = module::EErrorName)]` for error tests
- Burn test coins with `coin::burn_for_testing`
- Clean up all objects before `scenario.end()`

## Dependencies

- `openzeppelin_math` (v1.0.0) -- `u64::mul_div`, `u128::sqrt`, `rounding`
- `openzeppelin_access` (v1.0.0) -- access control

## Deployed

- Testnet: `0x780a3fbabee33e95c26d481a32d5cbca546e316be3ff2ef6d0a0419477c2f777`
