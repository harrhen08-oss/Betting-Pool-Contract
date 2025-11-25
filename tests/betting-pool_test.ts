import { Clarinet, Tx, Chain, Account, types } from "clarinet";

Clarinet.test({
  name: "Liquidity provider can deposit and withdraw from the betting pool",
  async fn(chain: Chain, accounts: Map<string, Account>) {
    const deployer = accounts.get("deployer")!;
    const lp = accounts.get("wallet_1")!;

    // Owner creates the market
    let block = chain.mineBlock([
      Tx.contractCall("betting-pool", "create-market", [
        types.utf8("Will BTC be above $100k by end of year?"),
        types.uint(1000),
      ], deployer.address),
    ]);

    block.receipts[0].result.expectOk().expectBool(true);

    // LP provides 1000 STX liquidity
    block = chain.mineBlock([
      Tx.contractCall("betting-pool", "provide-liquidity", [
        types.uint(1000_00000000), // 1000 STX in micro-STX
      ], lp.address),
    ]);

    const minted = block.receipts[0].result.expectOk().expectUint(1000_00000000);

    // Check LP shares
    let pool = chain.callReadOnlyFn("betting-pool", "get-pool", [], deployer.address);
    pool.result.expectTuple()["balance"].expectUint(1000_00000000);

    let lpShares = chain.callReadOnlyFn("betting-pool", "get-lp-shares", [
      types.principal(lp.address),
    ], deployer.address);
    lpShares.result.expectTuple()["shares"].expectUint(minted);

    // LP withdraws half the shares
    block = chain.mineBlock([
      Tx.contractCall("betting-pool", "withdraw-liquidity", [
        types.uint(500_00000000),
      ], lp.address),
    ]);

    block.receipts[0].result.expectOk().expectUint(500_00000000);

    pool = chain.callReadOnlyFn("betting-pool", "get-pool", [], deployer.address);
    pool.result.expectTuple()["balance"].expectUint(500_00000000);
  },
});

Clarinet.test({
  name: "Bettors can place bets and claim winnings after resolution",
  async fn(chain: Chain, accounts: Map<string, Account>) {
    const deployer = accounts.get("deployer")!;
    const lp = accounts.get("wallet_1")!;
    const yesBettor = accounts.get("wallet_2")!;
    const noBettor = accounts.get("wallet_3")!;

    // Create market
    let block = chain.mineBlock([
      Tx.contractCall("betting-pool", "create-market", [
        types.utf8("Will ETH be above $10k?"),
        types.uint(10),
      ], deployer.address),
    ]);
    block.receipts[0].result.expectOk().expectBool(true);

    // Provide initial liquidity: 1000 STX
    block = chain.mineBlock([
      Tx.contractCall("betting-pool", "provide-liquidity", [
        types.uint(1000_00000000),
      ], lp.address),
    ]);
    block.receipts[0].result.expectOk();

    // YES bettor stakes 100 STX, NO bettor stakes 300 STX
    block = chain.mineBlock([
      Tx.contractCall("betting-pool", "place-bet", [
        types.bool(true),
        types.uint(100_00000000),
      ], yesBettor.address),
      Tx.contractCall("betting-pool", "place-bet", [
        types.bool(false),
        types.uint(300_00000000),
      ], noBettor.address),
    ]);

    block.receipts[0].result.expectOk();
    block.receipts[1].result.expectOk();

    // Advance chain beyond resolve height
    chain.mineEmptyBlockUntil(15);

    // Resolve market in favor of YES
    block = chain.mineBlock([
      Tx.contractCall("betting-pool", "resolve-market", [
        types.bool(true),
      ], deployer.address),
    ]);
    block.receipts[0].result.expectOk().expectBool(true);

    // YES bettor claims winnings
    block = chain.mineBlock([
      Tx.contractCall("betting-pool", "claim-winnings", [], yesBettor.address),
    ]);

    const payout = block.receipts[0].result.expectOk().expectUint();
    // Sanity check: payout > original stake
    if (payout <= 100_00000000) {
      throw new Error("YES bettor payout should be greater than stake");
    }
  },
});
