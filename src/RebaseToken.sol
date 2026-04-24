// SPDX-// SPDX-License-Identifier: MIT

pragma solidity ^0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {AccessControl} from "@openzeppelin/contracts/access/AccessControl.sol";

/*
* @title RebaseToken
* @author surya singu
* @notice This is a cross-chain rebase token that incentivises users to deposit into a vault and gain interest in rewards.
* @notice The interest rate in the smart contract can only decrease
* @notice Each will user will have their own interest rate that is the global interest rate at the time of depositing.
*/
contract RebaseToken is ERC20, Ownable, AccessControl {
    error RebaseToken__InterestCanOnlyDecrease(uint256 oldInterestRate, uint256 newInterestRate);

    //state variables
    uint256 private constant PRECISION_FACTOR = 1e18;
    bytes32 private constant MINT_AND_BURN_ROLE = keccak256("MINT_AND_BURN_ROLE");
    uint256 private S_INTEREST_RATE = (5 * PRECISION_FACTOR) / 1e8; // 10^-8 == 1/ 10^8
    mapping(address => uint256) private s_userInterestRate;
    mapping(address => uint256) private s_userLastUpdatedTimestamp;

    /////////////////////
    // Events
    /////////////////////
    event InterestRateSet(uint256 newInterestRate);

    constructor() ERC20("RebaseToken", "RBT") Ownable(msg.sender) {}

    function grantMintAndBurnRole(address _account) external onlyOwner {
        _grantRole(MINT_AND_BURN_ROLE, _account);
    }

    /**
     * @notice Set the interest rate in the contract
     * @param newInterestRate The new interest rate to set
     * @dev The interest rate can only decrease
     */
    function setInterestRate(uint256 newInterestRate) external onlyOwner {
        if (newInterestRate >= S_INTEREST_RATE) {
            revert RebaseToken__InterestCanOnlyDecrease(S_INTEREST_RATE, newInterestRate);
        }
        S_INTEREST_RATE = newInterestRate;
        emit InterestRateSet(newInterestRate);
    }

    /**
     * @notice Get the principle balance of a user, this is the no.of tokens that have currently been minted to the user not including any interest that has accrued since the last time the user interacted with the protocol.
     * @param user the user to get the principle balance for
     * @return the principle balance of a user
     */
    function principleBalanceOf(address user) external view returns (uint256) {
        return super.balanceOf(user);
    }

    /**
     * @notice Mint the user tokens when they deposit into the vault
     * @param _to  the user to mint the tokens to
     * @param _amount the amount of tokens to mint
     */
    function mint(address _to, uint256 _amount, uint256 _userInterestRate) external onlyRole(MINT_AND_BURN_ROLE) {
        _mintAccruedInterest(_to);
        s_userInterestRate[_to] = _userInterestRate;
        _mint(_to, _amount);
    }

    /**
     * @notice Burn the user tokens when they withdraw from the vault
     * @param _from the user to burn the tokens from
     * @param _amount the amount of tokens to burn
     */
    function burn(address _from, uint256 _amount) external onlyRole(MINT_AND_BURN_ROLE) {
        _mintAccruedInterest(_from);
        _burn(_from, _amount);
    }

    /**
     * calculate the balance of the user including the interest that has accumulated since the last update
     * principle balance + some interest that has accrued
     * @param user the user to calculate the balance for
     * @return the balance of the user including the interest that has accumulated since the last update
     */
    function balanceOf(address user) public view override returns (uint256) {
        //current principal balance of the user
        //multiply principal balance by the interest that has accumulated since the last update
        return super.balanceOf(user) * _calculateUserAccumulatedInterestSinceLastUpdate(user) / PRECISION_FACTOR;
    }

    /**
     * @notice transfer tokens from one user to another
     * @param _recepient the user to transfer the tokens to
     * @param _amount the amount of tokens to transfer
     * @return True if the transfer was successful
     */
    function transfer(address _recepient, uint256 _amount) public override returns (bool) {
        _mintAccruedInterest(msg.sender);
        _mintAccruedInterest(_recepient);
        if (_amount == type(uint256).max) {
            _amount = balanceOf(msg.sender);
        }
        if (balanceOf(_recepient) == 0) {
            s_userInterestRate[_recepient] = s_userInterestRate[msg.sender];
        }
        return super.transfer(_recepient, _amount);
    }

    /**
     * @notice transfer tokens from one user to another
     * @param _sender the user to transfer the tokens from
     * @param _recepient the user to transfer the tokens to
     * @param _amount the amount of tokens to transfer
     * @return True if the transfer was successful
     */
    function transferFrom(address _sender, address _recepient, uint256 _amount) public override returns (bool) {
        _mintAccruedInterest(_sender);
        _mintAccruedInterest(_recepient);
        if (_amount == type(uint256).max) {
            _amount = balanceOf(_sender);
        }
        if (balanceOf(_recepient) == 0) {
            s_userInterestRate[_recepient] = s_userInterestRate[_sender];
        }
        return super.transferFrom(_sender, _recepient, _amount);
    }

    /**
     * @notice calculate the interest that has accumulated since the last update for a user
     * @param _user the user to calculate the interest accumulated for
     * @return linearInterest the interest that has accumulated since the last update for a user
     */
    function _calculateUserAccumulatedInterestSinceLastUpdate(address _user)
        internal
        view
        returns (uint256 linearInterest)
    {
        // principal amount (1 + (user interest rate * time elapsed))
        uint256 timeElapsed = block.timestamp - s_userLastUpdatedTimestamp[_user];
        linearInterest = (PRECISION_FACTOR + (s_userInterestRate[_user] * timeElapsed));
    }

    function _mintAccruedInterest(address _user) internal {
        uint256 previousPrincipleBalance = super.balanceOf(_user);
        uint256 currentBalance = balanceOf(_user);
        uint256 balanceIncrease = currentBalance - previousPrincipleBalance;
        s_userLastUpdatedTimestamp[_user] = block.timestamp;
        _mint(_user, balanceIncrease);
    }

    /**
     * @notice Get the interest rate for a user
     * @param _user the user to get the interest rate for
     * @return the current interest rate for a user
     */
    function getUserInterestRate(address _user) external view returns (uint256) {
        return s_userInterestRate[_user];
    }

    function getInterestRate() external view returns (uint256) {
        return S_INTEREST_RATE;
    }
}
