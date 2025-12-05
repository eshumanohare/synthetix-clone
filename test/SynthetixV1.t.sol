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
}
