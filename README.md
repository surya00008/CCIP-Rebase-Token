# Rebase Token CCIP Bridge

Foundry-powered implementation of a cross-chain rebase token using Chainlink CCIP.

Core goals:

- Interest-bearing token balances that grow over time based on per-user interest rates.
- Vault-based mint/redeem flow (ETH in, rebase token out).
- Burn-and-mint style cross-chain transfer via CCIP token pools.
- Deterministic local testing with `CCIPLocalSimulatorFork` across Sepolia and Arbitrum Sepolia forks.

## Project Layout

| Path                              | Description                                                                                            |
| --------------------------------- | ------------------------------------------------------------------------------------------------------ |
| `src/RebaseToken.sol`             | ERC20-compatible rebase token with per-user interest rate accounting and accrued-interest minting.     |
| `src/Vault.sol`                   | ETH vault that mints on `deposit()` and burns/sends ETH back on `redeem(uint256)`.                     |
| `src/RebaseTokenPool.sol`         | Custom CCIP `TokenPool` implementation that encodes user rate in bridge data and mints on destination. |
| `src/Interfaces/IRebaseToken.sol` | Interface shared by Vault/Pool for mint, burn, and interest-rate accessors.                            |
| `script/Deployer.s.sol`           | Deploys token + pool and registers pool with CCIP Token Admin Registry; also deploys Vault.            |
| `script/ConfigurePool.s.sol`      | Applies remote pool/token chain updates for CCIP pool routing.                                         |
| `script/BridgeTokens.s.sol`       | Approves LINK + token and sends CCIP message through router.                                           |
| `test/RebaseToken.t.sol`          | Unit tests for token and vault-level mint/redeem/rebase behavior.                                      |
| `test/CrossChain.t.sol`           | End-to-end cross-chain test from source fork to destination fork and back.                             |

## Prerequisites

- Foundry (`forge`, `cast`, `anvil`)
- Git submodules initialized (`lib/` dependencies)
- RPC URLs for at least Sepolia and Arbitrum Sepolia
- Optional: funded account/keystore for broadcasting scripts

Setup:

```bash
forge install
forge build --via-ir
```

Notes:

- `--via-ir` is useful for this repo when you hit stack-too-deep paths in tests.
- If your Foundry version warns about `rpc_endpoints` in `foundry.toml`, either update Foundry or move endpoint values to environment variables.

## Configuration

Create a `.env` with values such as:

```bash
SEPOLIA_RPC_URL=<your_sepolia_rpc>
ARB_SEPOLIA_RPC_URL=<your_arb_sepolia_rpc>
PRIVATE_KEY=<hex_private_key>
```

Then run scripts with `--rpc-url` and either:

- `--private-key $PRIVATE_KEY`, or
- `--account <keystore_name>` if using a Foundry keystore.

## Build and Test

```bash
# Build
forge build --via-ir

# Full test suite
forge test --via-ir

# Cross-chain integration test only
forge test --mc CrossChainTest --via-ir -vvv

# Re-run only failed tests
forge test --rerun --via-ir
```

## Scripts

### 1) Deploy Token + Pool

Deploy token and pool, grant pool role, and register pool in CCIP registry:

```bash
forge script script/Deployer.s.sol:TokenAndPoolDeployer \
	--rpc-url $SEPOLIA_RPC_URL \
	--private-key $PRIVATE_KEY \
	--broadcast
```

Deploy vault and grant vault mint/burn role:

```bash
forge script script/Deployer.s.sol:VaultDeployer \
	--rpc-url $SEPOLIA_RPC_URL \
	--private-key $PRIVATE_KEY \
	--broadcast \
	--sig "run(address)" <REBASE_TOKEN_ADDRESS>
```

### 2) Configure Pool Routing

```bash
forge script script/ConfigurePool.s.sol:ConfigurePoolScript \
	--rpc-url $SEPOLIA_RPC_URL \
	--private-key $PRIVATE_KEY \
	--broadcast \
	--sig "run(address,uint64,address,address,bool,uint128,uint128,bool,uint128,uint128)" \
	<LOCAL_POOL> <REMOTE_CHAIN_SELECTOR> <REMOTE_POOL> <REMOTE_TOKEN> false 0 0 false 0 0
```

### 3) Bridge Tokens via CCIP

```bash
forge script script/BridgeTokens.s.sol:BridgeTokensScript \
	--rpc-url $SEPOLIA_RPC_URL \
	--private-key $PRIVATE_KEY \
	--broadcast \
	--sig "run(address,uint64,address,uint256,address,address)" \
	<RECEIVER> <DEST_CHAIN_SELECTOR> <TOKEN> <AMOUNT> <LINK_TOKEN> <ROUTER>
```

## Quick Local Workflow

1. Run the integration test harness:

```bash
forge test --mc CrossChainTest --via-ir -vvv
```

2. For manual script-based runs, keep the same ordering:

- Deploy token/pool on each chain.
- Configure remote pool mapping both directions.
- Deploy vault on source chain and deposit.
- Send bridge message with LINK fee token.

## Troubleshooting

- `Stack too deep`: use `forge build --via-ir` and `forge test --via-ir`.
- `--rpc-url <URL> missing`: ensure env var is exported and non-empty before running scripts.
- `Keystore ... does not exist`: switch to `--private-key` or create/import the keystore name you pass in `--account`.
- Bridge appears to send but no destination mint: verify pool registration (`setPool`) and chain updates (`applyChainUpdates`) on both ends.
