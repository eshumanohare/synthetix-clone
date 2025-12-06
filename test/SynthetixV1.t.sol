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
}
