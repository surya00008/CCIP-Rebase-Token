// SPDX-// SPDX-License-Identifier: MIT

pragma solidity ^0.8.24;

import {Test, console} from "forge-std/Test.sol";
import {RebaseToken} from "../src/RebaseToken.sol";
import {Vault} from "../src/Vault.sol";
import {IRebaseToken} from "../src/Interfaces/IRebaseToken.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IAccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";

contract RejectEtherReceiver {
    Vault private immutable i_vault;

    constructor(Vault vault_) {
        i_vault = vault_;
    }

    function depositToVault() external payable {
        i_vault.deposit{value: msg.value}();
    }

    function redeemFromVault(uint256 amount) external {
        i_vault.redeem(amount);
    }

    receive() external payable {
        revert("no eth");
    }
}

contract RebaseTokenTest is Test {
    RebaseToken private rebaseToken;
    Vault private vault;

    address public owner = makeAddr("owner");
    address public user = makeAddr("user");

    function setUp() public {
        vm.startPrank(owner);
        rebaseToken = new RebaseToken();
        vault = new Vault(IRebaseToken(address(rebaseToken)));
        rebaseToken.grantMintAndBurnRole(address(vault));
        vm.stopPrank();
    }

    function addRewardsToVault(uint256 rewardAmount) public {
        (bool success,) = payable(address(vault)).call{value: rewardAmount}("");
    }

    function testDepositLinear(uint256 amount) public {
        amount = bound(amount, 1e5, type(uint96).max);
        // Deposit
        vm.startPrank(user);
        vm.deal(user, amount);
        vault.deposit{value: amount}();
        // check our rebase token balance
        uint256 startBalance = rebaseToken.balanceOf(user);
        console.log("startBalance", startBalance);
        assertEq(startBalance, amount);
        // warp the time and check the balance again
        vm.warp(block.timestamp + 1 hours);
        uint256 middleBalance = rebaseToken.balanceOf(user);
        assertGt(middleBalance, startBalance);
        // warp the time again by the same amount and check the balance again
        vm.warp(block.timestamp + 1 hours);
        uint256 endBalance = rebaseToken.balanceOf(user);
        assertGt(endBalance, middleBalance);

        assertApproxEqAbs(endBalance - middleBalance, middleBalance - startBalance, 1);
        vm.stopPrank();
    }

    function testRedeemStraightAway(uint256 amount) public {
        amount = bound(amount, 1e5, type(uint96).max);
        // Deposit
        vm.startPrank(user);
        vm.deal(user, amount);
        vault.deposit{value: amount}();
        assertEq(rebaseToken.balanceOf(user), amount);
        // Redeem straight away
        vault.redeem(type(uint256).max);
        assertEq(rebaseToken.balanceOf(user), 0);
        assertEq(address(user).balance, amount);
        vm.stopPrank();
    }

    function testRedeemAfterTimePassed(uint256 depositAmount, uint256 time) public {
        time = bound(time, 1000, type(uint96).max);
        depositAmount = bound(depositAmount, 1e5, type(uint96).max);
        // Deposit
        vm.deal(user, depositAmount);
        vm.prank(user);
        vault.deposit{value: depositAmount}();
        // warp the time and redeem
        vm.warp(block.timestamp + time);
        uint256 balanceAfterSomeTime = rebaseToken.balanceOf(user);
        // add the rewards to the vault
        vm.deal(owner, balanceAfterSomeTime - depositAmount);
        vm.prank(owner);
        addRewardsToVault(balanceAfterSomeTime - depositAmount);
        //Redeem
        vm.prank(user);
        vault.redeem(type(uint256).max);

        uint256 ethBalance = address(user).balance;

        assertEq(ethBalance, balanceAfterSomeTime);
        assertGt(ethBalance, depositAmount);
    }

    function testTransfer(uint256 amount, uint256 amountToSend) public {
        amount = bound(amount, 1e5 + 1e5, type(uint96).max);
        amountToSend = bound(amountToSend, 1e5, amount - 1e5);
        // Deposit
        vm.deal(user, amount);
        vm.prank(user);
        vault.deposit{value: amount}();

        address user2 = makeAddr("user2");
        uint256 userBalance = rebaseToken.balanceOf(user);
        uint256 user2Balance = rebaseToken.balanceOf(user2);
        assertEq(userBalance, amount);
        assertEq(user2Balance, 0);

        // owner reduces the interest rate
        vm.prank(owner);
        rebaseToken.setInterestRate(4e10);

        // transfer
        vm.prank(user);
        rebaseToken.transfer(user2, amountToSend);
        uint256 userBalanceAfterTransfer = rebaseToken.balanceOf(user);
        uint256 user2BalanceAfterTransfer = rebaseToken.balanceOf(user2);

        assertEq(userBalanceAfterTransfer, userBalance - amountToSend);
        assertEq(user2BalanceAfterTransfer, amountToSend);

        // check the user interest rate has been inherited (5e10 not 4e10)
        assertEq(rebaseToken.getUserInterestRate(user), 5e10);
        assertEq(rebaseToken.getUserInterestRate(user2), 5e10);
    }

    function testCannotSetInterestRate(uint256 newInterestRate) public {
        vm.prank(user);
        vm.expectPartialRevert(Ownable.OwnableUnauthorizedAccount.selector);
        rebaseToken.setInterestRate(newInterestRate);
    }

    function testCannotCallMintAndBurn() public {
        vm.prank(user);
        vm.expectPartialRevert(IAccessControl.AccessControlUnauthorizedAccount.selector);
        rebaseToken.mint(user, 100, rebaseToken.getInterestRate());
        vm.expectPartialRevert(IAccessControl.AccessControlUnauthorizedAccount.selector);
        rebaseToken.burn(user, 100);
    }

    function testgetPrincipleAmount(uint256 amount) public {
        amount = bound(amount, 1e5, type(uint96).max);
        // Deposit
        vm.deal(user, amount);
        vm.prank(user);
        vault.deposit{value: amount}();

        assertEq(rebaseToken.principleBalanceOf(user), amount);

        vm.warp(block.timestamp + 1 hours);
        assertEq(rebaseToken.principleBalanceOf(user), amount);
    }

    function testGetRebaseTokenAddress() public view {
        assertEq(vault.getRebaseTokenAddress(), address(rebaseToken));
    }

    function testGetRebaseToken() public view {
        assertEq(vault.getRebaseToken(), address(rebaseToken));
    }

    function testInterestRateCanOnlyDecrease(uint256 newInterestRate) public {
        uint256 intialInterestRate = rebaseToken.getInterestRate();
        newInterestRate = bound(newInterestRate, intialInterestRate, type(uint96).max);
        vm.prank(owner);
        vm.expectPartialRevert(RebaseToken.RebaseToken__InterestCanOnlyDecrease.selector);
        rebaseToken.setInterestRate(newInterestRate);
        assertEq(rebaseToken.getInterestRate(), intialInterestRate);
    }

    function testTransferMaxAmount(uint256 amount) public {
        amount = bound(amount, 1e5, type(uint96).max);
        vm.deal(user, amount);
        vm.prank(user);
        vault.deposit{value: amount}();

        address user2 = makeAddr("user2");
        vm.prank(user);
        rebaseToken.transfer(user2, type(uint256).max);

        assertEq(rebaseToken.balanceOf(user), 0);
        assertEq(rebaseToken.balanceOf(user2), amount);
    }

    function testTransferToExistingRecipientKeepsRecipientRate(uint256 amount, uint256 amountToSend) public {
        amount = bound(amount, 3e5, type(uint96).max);
        amountToSend = bound(amountToSend, 1e5, amount - 2e5);
        address user2 = makeAddr("user2");

        vm.deal(user, amount);
        vm.prank(user);
        vault.deposit{value: amount}();

        vm.prank(owner);
        rebaseToken.setInterestRate(4e10);

        vm.deal(user2, 1e5);
        vm.prank(user2);
        vault.deposit{value: 1e5}();

        assertEq(rebaseToken.getUserInterestRate(user), 5e10);
        assertEq(rebaseToken.getUserInterestRate(user2), 4e10);

        vm.prank(user);
        rebaseToken.transfer(user2, amountToSend);

        assertEq(rebaseToken.getUserInterestRate(user2), 4e10);
    }

    function testTransferFromMaxAmount(uint256 amount) public {
        amount = bound(amount, 1e5, type(uint96).max);
        vm.deal(user, amount);
        vm.prank(user);
        vault.deposit{value: amount}();

        address spender = makeAddr("spender");
        address recipient = makeAddr("recipient");

        vm.prank(user);
        rebaseToken.approve(spender, type(uint256).max);

        vm.prank(spender);
        rebaseToken.transferFrom(user, recipient, type(uint256).max);

        assertEq(rebaseToken.balanceOf(user), 0);
        assertEq(rebaseToken.balanceOf(recipient), amount);
        assertEq(rebaseToken.getUserInterestRate(recipient), 5e10);
    }

    function testTransferFromToExistingRecipientKeepsRecipientRate(uint256 amount, uint256 amountToSend) public {
        amount = bound(amount, 4e5, type(uint96).max);
        amountToSend = bound(amountToSend, 1e5, amount - 3e5);
        address spender = makeAddr("spender");
        address recipient = makeAddr("recipient");

        vm.deal(user, amount);
        vm.prank(user);
        vault.deposit{value: amount}();

        vm.prank(owner);
        rebaseToken.setInterestRate(4e10);

        vm.deal(recipient, 2e5);
        vm.prank(recipient);
        vault.deposit{value: 2e5}();

        vm.prank(user);
        rebaseToken.approve(spender, type(uint256).max);

        vm.prank(spender);
        rebaseToken.transferFrom(user, recipient, amountToSend);

        assertEq(rebaseToken.getUserInterestRate(recipient), 4e10);
    }

    function testRedeemRevertsWhenRecipientCannotReceiveEth(uint256 amount) public {
        amount = bound(amount, 1e5, type(uint96).max);
        RejectEtherReceiver receiver = new RejectEtherReceiver(vault);

        vm.deal(address(this), amount);
        receiver.depositToVault{value: amount}();
        assertEq(rebaseToken.balanceOf(address(receiver)), amount);

        vm.expectRevert(Vault.Vault__RedeemFailed.selector);
        receiver.redeemFromVault(type(uint256).max);
    }
}
