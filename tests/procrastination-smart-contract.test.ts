import {
  Clarinet,
  Tx,
  Chain,
  Account,
  types
} from 'https://deno.land/x/clarinet@v1.0.0/index.ts';
import { assertEquals } from 'https://deno.land/std@0.90.0/testing/asserts.ts';

Clarinet.test({
  name: "Ensure that tasks can be created successfully",
  async fn(chain: Chain, accounts: Map<string, Account>) {
    const deployer = accounts.get("deployer")!;
    
    let block = chain.mineBlock([
      Tx.contractCall("procrastination-smart-contract", "create-task", [
        types.ascii("Clean the dishes"),
        types.ascii("Household chore that has been postponed for weeks"),
        types.uint(3),
        types.uint(1000)
      ], deployer.address)
    ]);
    
    assertEquals(block.receipts.length, 1);
    assertEquals(block.height, 2);
    
    block.receipts[0].result.expectOk().expectUint(1);
  }
});

Clarinet.test({
  name: "Ensure that shame NFTs are minted for incomplete tasks",
  async fn(chain: Chain, accounts: Map<string, Account>) {
    const deployer = accounts.get("deployer")!;
    
    let block = chain.mineBlock([
      Tx.contractCall("procrastination-smart-contract", "create-task", [
        types.ascii("Take out trash"),
        types.ascii("Simple task that somehow never gets done"),
        types.uint(2),
        types.uint(100)
      ], deployer.address),
      
      Tx.contractCall("procrastination-smart-contract", "mark-task-incomplete", [
        types.uint(1)
      ], deployer.address)
    ]);
    
    assertEquals(block.receipts.length, 2);
    block.receipts[0].result.expectOk().expectUint(1);
    block.receipts[1].result.expectOk().expectUint(1);
  }
});

Clarinet.test({
  name: "Ensure that user statistics are properly tracked",
  async fn(chain: Chain, accounts: Map<string, Account>) {
    const deployer = accounts.get("deployer")!;
    
    let block = chain.mineBlock([
      Tx.contractCall("procrastination-smart-contract", "create-task", [
        types.ascii("Organize closet"),
        types.ascii("Annual task that becomes bi-annual"),
        types.uint(4),
        types.uint(2000)
      ], deployer.address)
    ]);
    
    let stats = chain.callReadOnlyFn("procrastination-smart-contract", "get-user-stats", [
      types.principal(deployer.address)
    ], deployer.address);
    
    stats.result.expectSome();
  }
});