// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

import {IERC20} from "lib/openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {console} from "forge-std/console.sol";

contract SynthetixV1 {
    IERC20 public stakingToken;
    IERC20 public rewardToken;

    // state variables
    address public owner;
    uint public lastUpdateTimestamp; // updates for every stake and unstake operation
    uint totalSupply;
    uint public rewardRate;
    uint public rewardPerTokenCurrent;
    uint public rewardReserveDuration = 7 days; // making sure that the contract has enough rewards to cover for the next 7 days without any reward addition
    uint public periodFinish; // rewards will not be distributed after the period has finished
    mapping(address => uint) public rewardPerTokenAtLastOperationFor; // stores the rewardPerToken at the last operation of a user
    mapping(address => uint) public rewardsUser;
    mapping(address => uint) public userBalance;

    // events
    event Staked(address indexed from, uint amount);
    event Unstaked(address indexed from, uint amount);
    event RewardsClaimed(address indexed from, uint amount);
    event RewardPerTokenUpdated(uint from, uint to);
    event RewardRateUpdated(uint from, uint to);
    event RewardDurationUpdated(uint newDeadline);

    // modifiers
    modifier onlyOwner() {
        require(msg.sender == owner, "OWNER ONLY");
        _;
    }

    modifier updateReward() {
        _updateReward();
        _;
    }

    // helper functions

    function lastTimeRewardApplicable() internal view returns (uint) {
        return block.timestamp < periodFinish? block.timestamp: periodFinish;
    }

    function _updateReward() internal {
        rewardPerTokenCurrent = calculateRewardPerToken();
        lastUpdateTimestamp = lastTimeRewardApplicable();
        if (rewardPerTokenCurrent >= rewardPerTokenAtLastOperationFor[msg.sender]) {
            rewardsUser[msg.sender] += (userBalance[msg.sender] * (rewardPerTokenCurrent - rewardPerTokenAtLastOperationFor[msg.sender])) / 1e18;
        }
        rewardPerTokenAtLastOperationFor[msg.sender] = rewardPerTokenCurrent;
    }

    function calculateRewardPerToken() internal view returns (uint) {
        if (totalSupply == 0) {
            return rewardPerTokenCurrent; // when no one has staked then rewardsPerTokenCurrent will remain 0, but if everyone unstaked then rewardsPerTokenCurrent will be the last rewardsPerTokenCurrent so that people can still claim rewards
        }
        return rewardPerTokenCurrent + ((rewardRate * (lastTimeRewardApplicable() - lastUpdateTimestamp) * 1e18) / totalSupply);
    }

    constructor(address _owner, address _stakingToken, address _rewardToken, uint _rewardRate) {
        owner = _owner;
        stakingToken = IERC20(_stakingToken);
        rewardToken = IERC20(_rewardToken);
        rewardRate = _rewardRate;
        periodFinish = block.timestamp + rewardReserveDuration;
    }

    // write functions
    function updateRewardRate(uint _rewardRate) external onlyOwner {
        rewardPerTokenCurrent = calculateRewardPerToken();
        lastUpdateTimestamp = block.timestamp;
        emit RewardRateUpdated(rewardRate, _rewardRate);
        rewardRate = _rewardRate;
    }

    function stake(uint amount) external updateReward() {
        require(amount > 0, "AMOUNT > 0");
        totalSupply += amount;
        userBalance[msg.sender] += amount;
        bool success = stakingToken.transferFrom(msg.sender, address(this), amount);
        require(success, "TRANSFER FAILED");
        emit Staked(msg.sender, amount);
    }

    function unstake(uint amount) public updateReward() {
        require(amount > 0, "AMOUNT > 0");
        require(userBalance[msg.sender] >= amount, "INSUFFICIENT BALANCE");
        totalSupply -= amount;
        userBalance[msg.sender] -= amount;
        bool success = stakingToken.transfer(msg.sender, amount);
        require(success, "TRANSFER FAILED");
        emit Unstaked(msg.sender, amount);
    }

    function claimRewards() public updateReward() returns (uint){
        uint rewards = rewardsUser[msg.sender];
        require(rewards > 0, "NO REWARDS TO CLAIM");
        rewardsUser[msg.sender] = 0;
        bool success = rewardToken.transfer(msg.sender, rewards);
        require(success, "TRANSFER FAILED");
        emit RewardsClaimed(msg.sender, rewards);
        return rewards;
    }

    function updateRewardDuration() external onlyOwner returns (bool, uint){
        // the owner can update the reward duration anytime
        // but we want to make sure that there are enough rewards in the contract to distribute till the next period finish
        if (block.timestamp < periodFinish) {
            uint remainingDuration = periodFinish - block.timestamp;
            uint rewardRemaining = (rewardRate * remainingDuration); // to be distributed before the period finishes
            uint rewardAfterPeriodFinish = (rewardRate * (periodFinish + rewardReserveDuration)); // to be distributed after the period finishes
            uint totalRewards = rewardRemaining + rewardAfterPeriodFinish;
            uint currentRewardBalance = rewardToken.balanceOf(address(this));
            if (totalRewards > currentRewardBalance) {
                return (false, totalRewards - currentRewardBalance);
            } else {
                periodFinish += rewardReserveDuration;
                emit RewardDurationUpdated(periodFinish);
                return (true, 0);
            }
        } else {
            rewardPerTokenCurrent = calculateRewardPerToken();
            uint rewardRequired = (rewardRate * (block.timestamp + rewardReserveDuration)); // to be distributed after the period finishes
            uint currentRewardBalance = rewardToken.balanceOf(address(this));
            if (rewardRequired > currentRewardBalance) {
                return (false, rewardRequired - currentRewardBalance);
            } else {
                periodFinish += rewardReserveDuration;
                emit RewardDurationUpdated(periodFinish);
                return (true, 0);
            }
        }
    }

    // exit from the position and claiming rewards in single transaction
    function unstakeAndClaim(uint amount) external returns (uint rewards) {
        unstake(amount);
        rewards = claimRewards();
    } 

}
