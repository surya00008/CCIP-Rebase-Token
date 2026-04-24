// SPDX-// SPDX-License-Identifier: MIT

pragma solidity ^0.8.24;

import {IRebaseToken} from "./Interfaces/IRebaseToken.sol";

contract Vault {
    IRebaseToken private immutable i_rebaseToken;

    /////////////////////
    // Events
    /////////////////////
    event Deposit(address indexed user, uint256 amount);
    event Redeem(address indexed user, uint256 amount);

    // Errors
    error Vault__RedeemFailed();

    constructor(IRebaseToken _rebaseToken) {
        i_rebaseToken = _rebaseToken;
    }

    receive() external payable {}

    /**
     * @notice allows users to deposit ETH into the vault and mint rebase tokens in return
     * @dev The user will receive rebase tokens equal to the amount of ETH they deposited
     */
    function deposit() external payable {
        uint256 interestRate = i_rebaseToken.getInterestRate();
        i_rebaseToken.mint(msg.sender, msg.value, interestRate);
        emit Deposit(msg.sender, msg.value);
    }

    /**
     * @notice allows users to redeem their rebase tokens for ETH
     * @param _amount the amount of rebase tokens to redeem
     * @dev The user will receive ETH equal to the amount of rebase tokens they redeemed
     */
    function redeem(uint256 _amount) external {
        if (_amount == type(uint256).max) {
            _amount = i_rebaseToken.balanceOf(msg.sender);
        }
        i_rebaseToken.burn(msg.sender, _amount);
        (bool success,) = payable(msg.sender).call{value: _amount}("");
        if (!success) {
            revert Vault__RedeemFailed();
        }
        emit Redeem(msg.sender, _amount);
    }

    /**
     * @notice Get the address of the rebase token contract
     * @return the address of the rebase token contract
     */
    function getRebaseToken() external view returns (address) {
        return address(i_rebaseToken);
    }

    /**
     * @notice Backward-compatible getter for the rebase token address
     * @return the address of the rebase token contract
     */
    function getRebaseTokenAddress() external view returns (address) {
        return address(i_rebaseToken);
    }
}
