# Betting Pool Contract – Documentary Script (≤ 5 minutes)

## 1. Hook – why prediction markets need trustless pool management (~40s)
“Prediction markets are powerful because prices aggregate information about the future. But most markets today still rely on a trusted operator to hold user funds, manage liquidity, and decide who gets paid. That’s a single point of failure.

In this project I built a **Betting Pool Contract** on Stacks that turns that trust assumption into code. Liquidity lives in a smart contract, not on an exchange. Rules for who wins and how payouts work are all on-chain and testable.”

## 2. High-level architecture (~50s)
“At a high level there are three roles:

- **Owner** – creates a market question and sets a block height when betting closes.
- **Liquidity providers** – deposit STX into a shared pool and receive LP shares.
- **Bettors** – place YES or NO bets against that pool.

Everything is implemented in one Clarity contract called `betting-pool.clar`, with tests driven by Clarinet and a small web UI to call the contract functions.”

## 3. Contract walk-through (~90s)
“In the contract we track:

- A single market’s metadata: `market-question`, `market-resolve-height`, and whether it has been resolved.
- The **liquidity pool state**: `pool-balance` and `total-shares`.
- A map of **LP positions** (`lp-shares`) and a map of **bettor positions** (`bets`).

Key write functions:

1. `create-market` – only the owner can call this. It stores the question and the resolve height after which betting is closed.
2. `provide-liquidity` – this is a new set of functions for depositing liquidity into the protocol. The first LP mints shares 1:1 with their STX deposit. Later LPs mint shares proportional to the existing pool, just like an AMM.
3. `withdraw-liquidity` – burns a user’s LP shares and sends them their proportional share of the pool.
4. `place-bet` – lets any account pick YES or NO and stake STX before the resolve height.
5. `resolve-market` – after the resolve block, the owner chooses the winning outcome (in a real deployment this could be an oracle or DAO vote).
6. `claim-winnings` – after resolution, winning bettors can claim a payout that is proportional to their stake versus total winning stake, paid directly from the pool.

There are also read-only helpers like `get-market`, `get-pool`, `get-bet`, and `get-lp-shares` for the UI and tests.”

## 4. Clarinet tests – proving the behavior (~60s)
“To make this trustless, we need more than just code – we need tests.

In `tests/betting-pool_test.ts` I use Clarinet to simulate realistic flows:

- **Liquidity flow test** – the deployer creates a market, one wallet provides 1000 STX as liquidity, and we assert that the LP receives the correct number of shares and that the pool balance matches. Then the LP withdraws half their shares and we assert the pool balance drops by half.

- **Betting and resolution test** – a liquidity provider seeds the pool, a YES bettor and a NO bettor place different size bets, we advance the chain past the resolve height, resolve the market in favor of YES, and finally assert that the YES bettor’s payout is greater than their initial stake.

These tests show that liquidity accounting and payouts behave as expected before anyone puts real value in the contract.”

## 5. UI and UX redesign (~75s)
“On top of the contract I built a small web UI in `ui/index.html`.

The **baseline UI** connects to a Stacks wallet and exposes all the important contract actions:

- Provide or withdraw liquidity
- Place a YES / NO bet
- Claim winnings
- Owner-only actions to create and resolve a market

Then I redesigned the experience for clarity:

- A dashboard-style **card layout** that separates *Market overview*, *Liquidity*, *Betting*, and *Owner controls* into distinct panels.
- **Toggle groups** for choosing YES vs NO rather than plain dropdowns or text inputs, which reduces user error.
- A unified **status and error bar** that surfaces what the app is doing – for example, when a transaction is broadcasting or when input is invalid.
- Copy tuned specifically for prediction markets, explaining what each action does in one or two lines.

The UI doesn’t hide any contract functionality but makes it much easier to understand the state of the pool at a glance.”

## 6. Closing – why this matters (~40s)
“Taken together, this project shows how you can manage a prediction market’s liquidity pool **without** trusting a central operator:

- Liquidity providers earn exposure to trading volume through on-chain math.
- Bettors interact with a transparent set of rules.
- All behavior is covered by Clarinet tests.
- And a focused UI makes the system approachable to non-developers.

That’s the Betting Pool Contract – a small step toward more trustless, composable prediction markets on Stacks.”
