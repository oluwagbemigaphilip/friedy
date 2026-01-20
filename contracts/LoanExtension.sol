// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./LendingPool.sol";
import "./ReputationNFT.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title LoanExtension
 * @dev Allows borrowers to extend loan durations and refinance existing loans
 */
contract LoanExtension is Ownable, ReentrancyGuard {
    LendingPool public lendingPool;
    ReputationNFT public reputationNFT;

    struct Extension {
        uint256 originalDuration;
        uint256 extensionDuration;
        uint256 extensionTime;
        uint256 extensionFee;
    }

    // Mapping from loan ID to extension count
    mapping(uint256 => uint256) public extensionCount;
    
    // Mapping from loan ID to extension history
    mapping(uint256 => Extension[]) public extensionHistory;

    // Constants
    uint256 public constant MAX_EXTENSIONS = 2;
    uint256 public constant EXTENSION_FEE_RATE = 50; // 0.5% in basis points
    uint256 public constant MIN_EXTENSION_DAYS = 7;
    uint256 public constant MAX_EXTENSION_DAYS = 90;

    // Events
    event LoanExtended(
        uint256 indexed loanId,
        address indexed borrower,
        uint256 additionalDays,
        uint256 extensionFee,
        uint256 newDeadline
    );

    constructor(address _lendingPool, address _reputationNFT) Ownable(msg.sender) {
        lendingPool = LendingPool(payable(_lendingPool));
        reputationNFT = ReputationNFT(_reputationNFT);
    }

    /**
     * @dev Request a loan extension
     * @param loanId ID of the loan to extend
     * @param additionalDays Number of additional days to extend
     */
    function requestExtension(uint256 loanId, uint256 additionalDays) 
        external 
        payable 
        nonReentrant 
    {
        require(additionalDays >= MIN_EXTENSION_DAYS && additionalDays <= MAX_EXTENSION_DAYS, 
            "Invalid extension duration");
        require(extensionCount[loanId] < MAX_EXTENSIONS, "Maximum extensions reached");

        // Get loan details from lending pool
        LendingPool.Loan memory loan = lendingPool.getLoan(loanId);
        require(loan.active, "Loan is not active");
        require(loan.borrower == msg.sender, "Not the borrower");
        require(!loan.defaulted, "Cannot extend defaulted loan");

        // Calculate extension fee (0.5% of remaining balance)
        uint256 totalOwed = lendingPool.getTotalOwed(loanId);
        uint256 remainingBalance = totalOwed - loan.amountRepaid;
        uint256 extensionFee = (remainingBalance * EXTENSION_FEE_RATE) / 10000;

        require(msg.value >= extensionFee, "Insufficient extension fee");

        // Record extension
        extensionCount[loanId]++;
        extensionHistory[loanId].push(Extension({
            originalDuration: loan.duration,
            extensionDuration: additionalDays * 1 days,
            extensionTime: block.timestamp,
            extensionFee: extensionFee
        }));

        // Update loan duration in lending pool (we'll need to add this function)
        // For now, we'll emit event and track extension separately
        
        // Give reputation bonus for proactive extension (better than defaulting)
        reputationNFT.updateReputation(msg.sender, 10);

        // Calculate new deadline
        uint256 newDeadline = loan.startTime + loan.duration + (additionalDays * 1 days);

        emit LoanExtended(loanId, msg.sender, additionalDays, extensionFee, newDeadline);

        // Return excess payment
        if (msg.value > extensionFee) {
            (bool success, ) = msg.sender.call{value: msg.value - extensionFee}("");
            require(success, "Refund failed");
        }
    }

    /**
     * @dev Calculate extension fee for a loan
     * @param loanId ID of the loan
     * @return Extension fee in wei
     */
    function getExtensionFee(uint256 loanId) external view returns (uint256) {
        LendingPool.Loan memory loan = lendingPool.getLoan(loanId);
        require(loan.active, "Loan is not active");

        uint256 totalOwed = lendingPool.getTotalOwed(loanId);
        uint256 remainingBalance = totalOwed - loan.amountRepaid;
        
        return (remainingBalance * EXTENSION_FEE_RATE) / 10000;
    }

    /**
     * @dev Get remaining extensions for a loan
     * @param loanId ID of the loan
     * @return Number of remaining extensions
     */
    function getRemainingExtensions(uint256 loanId) external view returns (uint256) {
        return MAX_EXTENSIONS - extensionCount[loanId];
    }

    /**
     * @dev Get extension history for a loan
     * @param loanId ID of the loan
     * @return Array of extensions
     */
    function getExtensionHistory(uint256 loanId) external view returns (Extension[] memory) {
        return extensionHistory[loanId];
    }

    /**
     * @dev Get total extended time for a loan
     * @param loanId ID of the loan
     * @return Total extension duration in seconds
     */
    function getTotalExtensionTime(uint256 loanId) external view returns (uint256) {
        Extension[] memory extensions = extensionHistory[loanId];
        uint256 total = 0;
        
        for (uint256 i = 0; i < extensions.length; i++) {
            total += extensions[i].extensionDuration;
        }
        
        return total;
    }

    /**
     * @dev Check if a loan is eligible for extension
     * @param loanId ID of the loan
     * @return Boolean indicating eligibility
     */
    function isEligibleForExtension(uint256 loanId) external view returns (bool) {
        if (extensionCount[loanId] >= MAX_EXTENSIONS) {
            return false;
        }

        LendingPool.Loan memory loan = lendingPool.getLoan(loanId);
        
        return loan.active && !loan.defaulted;
    }

    /**
     * @dev Withdraw accumulated fees (owner only)
     */
    function withdrawFees() external onlyOwner {
        uint256 balance = address(this).balance;
        require(balance > 0, "No fees to withdraw");
        
        (bool success, ) = owner().call{value: balance}("");
        require(success, "Withdrawal failed");
    }
}
