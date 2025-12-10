// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {Test} from "forge-std/Test.sol";
import {SynthetixV1} from "../src/SynthetixV1.sol";
import {ERC20Mock} from "lib/openzeppelin-contracts/contracts/mocks/token/ERC20Mock.sol";
import {console} from "forge-std/console.sol";

contract SynthetixV1Test is Test {
    SynthetixV1 public synthetixV1;

    ERC20Mock private stakingToken;
    ERC20Mock private rewardToken;
    uint private rewardRate = 100;
    address private owner = makeAddr("owner");
    address private alice = makeAddr("alice");
    address private bob = makeAddr("bob");
    
    function setUp() public {
        stakingToken = new ERC20Mock();
        rewardToken = new ERC20Mock();
        synthetixV1 = new SynthetixV1(owner, address(stakingToken), address(rewardToken), rewardRate);
    }

    function test_SingleStakeRewardCalculation() public {
        // Setup: Mint staking tokens to Alice
        uint256 stakeAmount = 1000e18;
        stakingToken.mint(alice, stakeAmount);
        
        // Alice approves the contract to spend her tokens
        vm.prank(alice);
        stakingToken.approve(address(synthetixV1), stakeAmount);
        
        // Alice stakes
        vm.prank(alice);
        synthetixV1.stake(stakeAmount);
        
        // Advance time (1 day = 86400 seconds)
        uint256 timeElapsed = 86400;
        vm.warp(block.timestamp + timeElapsed);
        
        // Calculate expected rewards using the formula:
        // amountStaked[alice] * RewardRate * (time staked) / totalSupply
        // Since Alice is the only staker, totalSupply = userBalance(alice) = stakeAmount
        uint256 totalSupply = synthetixV1.userBalance(alice);
        uint256 expectedRewards = (stakeAmount * rewardRate * timeElapsed) / totalSupply;
        
        // Mint reward tokens to contract so it can pay out rewards
        rewardToken.mint(address(synthetixV1), expectedRewards * 2);
        
        // Claim rewards (this triggers updateReward modifier which updates rewardsUser)
        vm.prank(alice);
        uint aliceRewards = synthetixV1.claimRewards();
        
        // Verify Alice received the expected rewards matching the formula
        assertEq(aliceRewards, expectedRewards, "Alice should receive rewards matching the formula");
    }

    function test_DoubleStakeRewardCalculation() public {
        uint stakeAmount = 1000e18;
        stakingToken.mint(alice, stakeAmount);
        stakingToken.mint(bob, stakeAmount);

        vm.prank(alice);
        stakingToken.approve(address(synthetixV1), stakeAmount);
        vm.prank(bob);
        stakingToken.approve(address(synthetixV1), stakeAmount);

        // alice stakes 1000
        // 1 day passes
        // bob stakes 1000
        // 2 day passes
        // bob unstakes 1000
        // 1 day passes
        // alice unstakes 1000

        vm.prank(alice);
        synthetixV1.stake(stakeAmount);

        vm.warp(block.timestamp + 1 days);

        vm.prank(bob);
        synthetixV1.stake(stakeAmount);

        vm.warp(block.timestamp + 2 days);

        vm.prank(bob);
        synthetixV1.unstake(stakeAmount);

        vm.warp(block.timestamp + 1 days);
        
        vm.prank(alice);
        synthetixV1.unstake(stakeAmount);

        uint expectedRewardForAlice = 1000 * (((rewardRate * 1 days) / 1000) + ((rewardRate * 2 days) / 2000) + ((rewardRate * 1 days) / 1000));
        uint expectedRewardForBob = 1000 * (((rewardRate * 2 days) / 2000));

        rewardToken.mint(address(synthetixV1), expectedRewardForAlice * 2);
        
        vm.prank(alice);
        uint rewardAlice = synthetixV1.claimRewards();
        vm.prank(bob);
        uint rewardBob = synthetixV1.claimRewards();

        assertEq(rewardAlice, expectedRewardForAlice);
        assertEq(rewardBob, expectedRewardForBob);
    }

    function test_DoubleStakeAliceRewardCalculation() public {
        uint stakeAmount = 1000e18;
        stakingToken.mint(alice, 2 * stakeAmount);
        stakingToken.mint(bob, stakeAmount);

        vm.prank(alice);
        stakingToken.approve(address(synthetixV1), 2 * stakeAmount);
        vm.prank(bob);
        stakingToken.approve(address(synthetixV1), stakeAmount);

        // alice stakes 1000
        // 1 day passes
        // bob stakes 1000
        // 2 day passes
        // alice stakes 1000
        // 1 day passes
        // bob unstakes 1000
        // 1 day passes
        // alice unstakes 2000

        vm.prank(alice);
        synthetixV1.stake(stakeAmount);

        vm.warp(block.timestamp + 1 days);

        vm.prank(bob);
        synthetixV1.stake(stakeAmount);

        vm.warp(block.timestamp + 2 days);
        
        vm.prank(alice);
        synthetixV1.stake(stakeAmount);
        
        vm.warp(block.timestamp + 1 days);

        vm.prank(bob);
        synthetixV1.unstake(stakeAmount);

        vm.warp(block.timestamp + 1 days);
        
        vm.prank(alice);
        synthetixV1.unstake(2 * stakeAmount);

        uint expectedRewardForAlice = 1000 * (((rewardRate * 1 days) / 1000) + ((rewardRate * 2 days) / 2000)) + 2000 * ((rewardRate * 1 days) / 3000) + 2000 * ((rewardRate * 1 days) / 2000);
        uint expectedRewardForBob = 1000 * (((rewardRate * 2 days) / 2000) + ((rewardRate * 1 days) / 3000));

        rewardToken.mint(address(synthetixV1), expectedRewardForAlice * 2);
        
        vm.prank(alice);
        uint rewardAlice = synthetixV1.claimRewards();
        vm.prank(bob);
        uint rewardBob = synthetixV1.claimRewards();

        assertEq(rewardAlice, expectedRewardForAlice);
        assertEq(rewardBob, expectedRewardForBob);
    }

    function test_RewardRateUpdateCase() public {
        uint stakeAmount = 1000e18;
        uint initialRate = 100;
        uint newRate = 200;
        
        // Setup: Mint tokens to Alice and Bob
        stakingToken.mint(alice, stakeAmount);
        stakingToken.mint(bob, stakeAmount);
        
        vm.prank(alice);
        stakingToken.approve(address(synthetixV1), stakeAmount);
        vm.prank(bob);
        stakingToken.approve(address(synthetixV1), stakeAmount);
        
        // Phase 1: Alice stakes with initial rate (100)
        vm.prank(alice);
        synthetixV1.stake(stakeAmount);
        
        // Phase 1: 1 day passes with initial rate (100)
        // Alice's rewards: stakeAmount * initialRate * 1 day / totalSupply = 100 * 1 day
        vm.warp(block.timestamp + 1 days);
        
        // Phase 2: Owner updates reward rate from 100 to 200
        // This should update rewardPerTokenCurrent before changing the rate
        vm.prank(owner);
        synthetixV1.updateRewardRate(newRate);
        
        // Verify rate was updated
        assertEq(synthetixV1.rewardRate(), newRate, "Reward rate should be updated to 200");
        
        // Phase 2: 1 day passes with new rate (200), Alice still the only staker
        // Alice's rewards: stakeAmount * newRate * 1 day / totalSupply = 200 * 1 day
        vm.warp(block.timestamp + 1 days);
        
        // Phase 3: Bob stakes (totalSupply becomes 2000e18)
        vm.prank(bob);
        synthetixV1.stake(stakeAmount);
        
        // Phase 3: 1 day passes with new rate (200), both Alice and Bob staked
        // Alice's rewards: stakeAmount * newRate * 1 day / totalSupply = 100 * 1 day
        // Bob's rewards: stakeAmount * newRate * 1 day / totalSupply = 100 * 1 day
        vm.warp(block.timestamp + 1 days);
        
        // Phase 4: Test unstaking after rate change - Bob unstakes
        // This should update Bob's rewards before unstaking
        vm.prank(bob);
        synthetixV1.unstake(stakeAmount);
        
        // Phase 4: 1 day passes with new rate (200), only Alice staked now
        // Alice's rewards: stakeAmount * newRate * 1 day / totalSupply = 200 * 1 day
        vm.warp(block.timestamp + 1 days);
        
        // Calculate expected rewards using the formula for each phase
        // Phase 1: 1000e18 * 100 * 1 day / 1000e18 = 100 * 1 day
        // Phase 2: 1000e18 * 200 * 1 day / 1000e18 = 200 * 1 day
        // Phase 3: 1000e18 * 200 * 1 day / 2000e18 = 100 * 1 day
        // Phase 4: 1000e18 * 200 * 1 day / 1000e18 = 200 * 1 day
        uint256 totalExpectedRewardsAlice = (stakeAmount * initialRate * 1 days) / stakeAmount 
                                          + (stakeAmount * newRate * 1 days) / stakeAmount 
                                          + (stakeAmount * newRate * 1 days) / (2 * stakeAmount)
                                          + (stakeAmount * newRate * 1 days) / stakeAmount;
        uint256 totalExpectedRewardsBob = (stakeAmount * newRate * 1 days) / (2 * stakeAmount);
        
        // Verify only owner can update reward rate
        vm.prank(alice);
        vm.expectRevert("OWNER ONLY");
        synthetixV1.updateRewardRate(300);
        
        // Verify rate is still 200
        assertEq(synthetixV1.rewardRate(), newRate, "Reward rate should still be 200");
        
        // Test multiple rate changes - owner changes rate again
        vm.prank(owner);
        synthetixV1.updateRewardRate(300);
        assertEq(synthetixV1.rewardRate(), 300, "Reward rate should be updated to 300");
        
        // Phase 5: 1 day passes with rate 300, only Alice staked
        vm.warp(block.timestamp + 1 days);
        totalExpectedRewardsAlice += (stakeAmount * 300 * 1 days) / stakeAmount;
        
        // Mint reward tokens to contract
        rewardToken.mint(address(synthetixV1), (totalExpectedRewardsAlice + totalExpectedRewardsBob) * 2);
        
        // Claim rewards and verify
        vm.prank(alice);
        uint256 aliceRewards = synthetixV1.claimRewards();
        vm.prank(bob);
        uint256 bobRewards = synthetixV1.claimRewards();
        
        // Verify Alice received correct rewards across all phases
        assertEq(aliceRewards, totalExpectedRewardsAlice, "Alice should receive rewards from all phases including multiple rate changes");
        // Verify Bob received correct rewards (only phase 3)
        assertEq(bobRewards, totalExpectedRewardsBob, "Bob should receive rewards only from phase 3");
    }

    function test_UpdateRewardDuration_Success_BeforePeriodFinish() public {
        // Get initial periodFinish from contract (set in constructor to block.timestamp + 7 days)
        uint initialPeriodFinish = synthetixV1.periodFinish();
        
        // Advance time by 2 days (still before periodFinish)
        vm.warp(block.timestamp + 2 days);
        
        // Calculate required rewards:
        // remainingDuration = periodFinish - block.timestamp = (initialPeriodFinish) - (block.timestamp + 2 days) = 5 days
        // rewardRemaining = rewardRate * remainingDuration = 100 * 5 days
        // rewardAfterPeriodFinish = rewardRate * (periodFinish + rewardReserveDuration) = 100 * (initialPeriodFinish + 7 days)
        // totalRewards = rewardRemaining + rewardAfterPeriodFinish
        uint remainingDuration = initialPeriodFinish - block.timestamp;
        uint rewardRemaining = rewardRate * remainingDuration;
        uint rewardAfterPeriodFinish = rewardRate * (initialPeriodFinish + 7 days);
        uint totalRewards = rewardRemaining + rewardAfterPeriodFinish;
        
        // Mint enough reward tokens to contract
        rewardToken.mint(address(synthetixV1), totalRewards);
        
        // Owner updates reward duration
        vm.prank(owner);
        (bool success, uint amountNeeded) = synthetixV1.updateRewardDuration();
        
        // Verify success
        assertTrue(success, "Update should succeed with sufficient rewards");
        assertEq(amountNeeded, 0, "No additional amount needed");
        
        // Verify periodFinish was extended by 7 days
        assertEq(synthetixV1.periodFinish(), initialPeriodFinish + 7 days, "Period finish should be extended by 7 days");
    }

    function test_UpdateRewardDuration_Failure_InsufficientRewards_BeforePeriodFinish() public {
        // Get initial periodFinish from contract
        uint initialPeriodFinish = synthetixV1.periodFinish();
        
        // Advance time by 2 days
        vm.warp(block.timestamp + 2 days);
        
        // Calculate required rewards
        uint remainingDuration = initialPeriodFinish - block.timestamp;
        uint rewardRemaining = rewardRate * remainingDuration;
        uint rewardAfterPeriodFinish = rewardRate * (initialPeriodFinish + 7 days);
        uint totalRewards = rewardRemaining + rewardAfterPeriodFinish;
        
        // Mint insufficient reward tokens (only half of what's needed)
        rewardToken.mint(address(synthetixV1), totalRewards / 2);
        
        // Owner tries to update reward duration
        vm.prank(owner);
        (bool success, uint amountNeeded) = synthetixV1.updateRewardDuration();
        
        // Verify failure
        assertFalse(success, "Update should fail with insufficient rewards");
        assertEq(amountNeeded, totalRewards - (totalRewards / 2), "Should return the amount needed");
        
        // Verify periodFinish was NOT extended
        assertEq(synthetixV1.periodFinish(), initialPeriodFinish, "Period finish should not be extended");
    }

    function test_UpdateRewardDuration_Success_AfterPeriodFinish() public {
        // Get initial periodFinish from contract (set in constructor to block.timestamp + 7 days)
        uint initialPeriodFinish = synthetixV1.periodFinish();
        
        // Advance time past periodFinish (8 days)
        vm.warp(block.timestamp + 8 days);
        
        // Calculate required rewards:
        // rewardRequired = rewardRate * (block.timestamp + rewardReserveDuration)
        // = rewardRate * (block.timestamp + 7 days)
        uint currentTimestamp = block.timestamp;
        uint rewardRequired = rewardRate * (currentTimestamp + 7 days);
        
        // Mint enough reward tokens to contract
        rewardToken.mint(address(synthetixV1), rewardRequired);
        
        // Owner updates reward duration
        vm.prank(owner);
        (bool success, uint amountNeeded) = synthetixV1.updateRewardDuration();
        
        // Verify success
        assertTrue(success, "Update should succeed with sufficient rewards");
        assertEq(amountNeeded, 0, "No additional amount needed");
        
        // Verify periodFinish was extended by 7 days from the previous periodFinish
        // The implementation does: periodFinish += rewardReserveDuration
        assertEq(synthetixV1.periodFinish(), initialPeriodFinish + 7 days, "Period finish should be extended by 7 days from previous periodFinish");
    }

    function test_UpdateRewardDuration_Failure_InsufficientRewards_AfterPeriodFinish() public {
        // Get initial periodFinish from contract
        uint initialPeriodFinish = synthetixV1.periodFinish();
        
        // Advance time past periodFinish (8 days)
        vm.warp(block.timestamp + 8 days);
        
        // Calculate required rewards
        uint currentTimestamp = block.timestamp;
        uint rewardRequired = rewardRate * (currentTimestamp + 7 days);
        
        // Mint insufficient reward tokens (only half of what's needed)
        rewardToken.mint(address(synthetixV1), rewardRequired / 2);
        
        // Owner tries to update reward duration
        vm.prank(owner);
        (bool success, uint amountNeeded) = synthetixV1.updateRewardDuration();
        
        // Verify failure
        assertFalse(success, "Update should fail with insufficient rewards");
        assertEq(amountNeeded, rewardRequired - (rewardRequired / 2), "Should return the amount needed");
        
        // Verify periodFinish was NOT extended
        assertEq(synthetixV1.periodFinish(), initialPeriodFinish, "Period finish should not be extended");
    }

    function test_UpdateRewardDuration_OnlyOwner() public {
        // Try to call as non-owner (Alice)
        vm.prank(alice);
        vm.expectRevert("OWNER ONLY");
        synthetixV1.updateRewardDuration();
        
        // Verify owner can call it (with enough rewards)
        uint initialPeriodFinish = synthetixV1.periodFinish();
        vm.warp(block.timestamp + 2 days);
        uint remainingDuration = initialPeriodFinish - block.timestamp;
        uint rewardRemaining = rewardRate * remainingDuration;
        uint rewardAfterPeriodFinish = rewardRate * (initialPeriodFinish + 7 days);
        uint totalRewards = rewardRemaining + rewardAfterPeriodFinish;
        rewardToken.mint(address(synthetixV1), totalRewards);
        
        vm.prank(owner);
        (bool success,) = synthetixV1.updateRewardDuration();
        assertTrue(success, "Owner should be able to update reward duration");
    }

    function test_UpdateRewardDuration_MultipleUpdates() public {
        // Get initial periodFinish from contract
        uint initialPeriodFinish = synthetixV1.periodFinish();
        
        // First update: before periodFinish
        vm.warp(block.timestamp + 2 days);
        uint remainingDuration = initialPeriodFinish - block.timestamp;
        uint rewardRemaining = rewardRate * remainingDuration;
        uint rewardAfterPeriodFinish = rewardRate * (initialPeriodFinish + 7 days);
        uint totalRewards1 = rewardRemaining + rewardAfterPeriodFinish;
        rewardToken.mint(address(synthetixV1), totalRewards1);
        
        vm.prank(owner);
        (bool success1,) = synthetixV1.updateRewardDuration();
        assertTrue(success1, "First update should succeed");
        
        uint firstUpdatePeriodFinish = synthetixV1.periodFinish();
        assertEq(firstUpdatePeriodFinish, initialPeriodFinish + 7 days, "First update should extend by 7 days");
        
        // Second update: still before new periodFinish
        vm.warp(block.timestamp + 1 days);
        remainingDuration = firstUpdatePeriodFinish - block.timestamp;
        rewardRemaining = rewardRate * remainingDuration;
        rewardAfterPeriodFinish = rewardRate * (firstUpdatePeriodFinish + 7 days);
        uint totalRewards2 = rewardRemaining + rewardAfterPeriodFinish;
        rewardToken.mint(address(synthetixV1), totalRewards2);
        
        vm.prank(owner);
        (bool success2,) = synthetixV1.updateRewardDuration();
        assertTrue(success2, "Second update should succeed");
        
        uint secondUpdatePeriodFinish = synthetixV1.periodFinish();
        assertEq(secondUpdatePeriodFinish, firstUpdatePeriodFinish + 7 days, "Second update should extend by another 7 days");
    }
}
