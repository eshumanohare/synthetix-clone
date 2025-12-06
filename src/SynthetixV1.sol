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
    mapping(address => uint) public rewardPerTokenAtLastOperationFor; // stores the rewardPerToken at the last operation of a user
    mapping(address => uint) public rewardsUser;
    mapping(address => uint) public userBalance;

    // events
    event Staked(address indexed from, uint amount);
    event Unstaked(address indexed from, uint amount);
    event RewardsClaimed(address indexed from, uint amount);
    event RewardPerTokenUpdated(uint from, uint to);
    event RewardRateUpdated(uint from, uint to);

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
    function _updateReward() internal {
        rewardPerTokenCurrent = calculateRewardPerToken();
        lastUpdateTimestamp = block.timestamp;
        if (rewardPerTokenCurrent >= rewardPerTokenAtLastOperationFor[msg.sender]) {
            rewardsUser[msg.sender] += (userBalance[msg.sender] * (rewardPerTokenCurrent - rewardPerTokenAtLastOperationFor[msg.sender])) / 1e18;
        }
        rewardPerTokenAtLastOperationFor[msg.sender] = rewardPerTokenCurrent;
    }

    function calculateRewardPerToken() internal view returns (uint) {
        if (totalSupply == 0) {
            return rewardPerTokenCurrent; // when no one has staked then rewardsPerTokenCurrent will remain 0, but if everyone unstaked then rewardsPerTokenCurrent will be the last rewardsPerTokenCurrent so that people can still claim rewards
        }
        return rewardPerTokenCurrent + ((rewardRate * (block.timestamp - lastUpdateTimestamp) * 1e18) / totalSupply);
    }

    constructor(address _owner, address _stakingToken, address _rewardToken, uint _rewardRate) {
        owner = _owner;
        stakingToken = IERC20(_stakingToken);
        rewardToken = IERC20(_rewardToken);
        rewardRate = _rewardRate;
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

    // exit from the position and claiming rewards in single transaction
    function unstakeAndClaim(uint amount) external returns (uint rewards) {
        unstake(amount);
        rewards = claimRewards();
    } 

}
