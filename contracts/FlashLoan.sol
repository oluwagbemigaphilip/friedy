// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./LendingPool.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title FlashLoan
 * @dev Enable flash loans for arbitrage and liquidation opportunities
 */
contract FlashLoan is Ownable, ReentrancyGuard {
    LendingPool public lendingPool;

    // Flash loan fee: 0.09% (9 basis points)
    uint256 public constant FLASH_FEE_RATE = 9;

    // Events
    event FlashLoan(
        address indexed borrower,
        uint256 amount,
        uint256 fee,
        address indexed receiver
    );

    constructor(address _lendingPool) Ownable(msg.sender) {
        lendingPool = LendingPool(payable(_lendingPool));
    }

    /**
     * @dev Execute a flash loan
     * @param receiver Address to receive the flash loan
     * @param amount Amount to borrow
     * @param data Arbitrary data to pass to receiver
     */
    function flashLoan(
        address receiver,
        uint256 amount,
        bytes calldata data
    ) external nonReentrant {
        require(receiver != address(0), "Invalid receiver");
        require(amount > 0, "Amount must be positive");

        uint256 balanceBefore = address(this).balance;
        uint256 fee = _flashFee(amount);
        uint256 totalOwed = amount + fee;

        // Check pool has sufficient liquidity
        uint256 available = maxFlashLoan();
        require(amount <= available, "Insufficient liquidity");

        // Transfer flash loan amount to receiver
        (bool success, ) = receiver.call{value: amount}("");
        require(success, "Transfer to receiver failed");

        // Call receiver's callback
        IFlashLoanReceiver(receiver).onFlashLoan(msg.sender, amount, fee, data);

        // Verify repayment
        require(address(this).balance >= balanceBefore + fee, 
            "Flash loan not repaid");

        // Transfer fee to owner/protocol
        if (fee > 0) {
            (bool feeSuccess, ) = owner().call{value: fee}("");
            require(feeSuccess, "Fee transfer failed");
        }

        emit FlashLoan(msg.sender, amount, fee, receiver);
    }

    /**
     * @dev Calculate flash loan fee
     * @param amount Loan amount
     * @return fee Flash loan fee
     */
    function flashFee(uint256 amount) external pure returns (uint256) {
        return _flashFee(amount);
    }

    /**
     * @dev Internal flash fee calculation
     */
    function _flashFee(uint256 amount) internal pure returns (uint256) {
        return (amount * FLASH_FEE_RATE) / 10000;
    }

    /**
     * @dev Get maximum flash loan amount available
     * @return Maximum amount that can be flash loaned
     */
    function maxFlashLoan() public view returns (uint256) {
        // Available liquidity from lending pool
        uint256 totalLiquidity = lendingPool.totalLiquidity();
        uint256 totalBorrowed = lendingPool.totalBorrowed();
        
        if (totalLiquidity > totalBorrowed) {
            return totalLiquidity - totalBorrowed;
        }
        
        return 0;
    }

    /**
     * @dev Receive ETH from lending pool
     */
    receive() external payable {}

    /**
     * @dev Withdraw ETH (owner only)
     */
    function withdraw() external onlyOwner {
        uint256 balance = address(this).balance;
        require(balance > 0, "No balance to withdraw");
        
        (bool success, ) = owner().call{value: balance}("");
        require(success, "Withdrawal failed");
    }
}

/**
 * @title IFlashLoanReceiver
 * @dev Interface for flash loan receivers
 */
interface IFlashLoanReceiver {
    /**
     * @dev Callback function for flash loan
     * @param initiator Original caller of the flash loan
     * @param amount Amount borrowed
     * @param fee Fee to be paid
     * @param data Arbitrary data
     */
    function onFlashLoan(
        address initiator,
        uint256 amount,
        uint256 fee,
        bytes calldata data
    ) external;
}
