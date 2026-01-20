// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "./LendingPool.sol";
import "./ReputationNFT.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @title HybridLending
 * @dev Enable hybrid lending with partial collateral to unlock higher limits and lower rates
 */
contract HybridLending is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    LendingPool public lendingPool;
    ReputationNFT public reputationNFT;

    struct HybridLoan {
        address borrower;
        uint256 loanAmount;
        uint256 collateralAmount;
        uint256 collateralRatio; // In basis points (e.g., 15000 = 150%)
        address collateralToken; // address(0) for ETH
        uint256 interestRate;
        uint256 startTime;
        uint256 duration;
        uint256 amountRepaid;
        bool active;
        bool liquidated;
    }

    // Loan ID counter
    uint256 private _loanIdCounter;

    // Mapping from loan ID to hybrid loan data
    mapping(uint256 => HybridLoan) public hybridLoans;

    // Mapping from borrower to their hybrid loan IDs
    mapping(address => uint256[]) public borrowerHybridLoans;

    // Constants
    uint256 public constant MIN_COLLATERAL_RATIO = 5000;  // 50%
    uint256 public constant MAX_COLLATERAL_RATIO = 15000; // 150%
    uint256 public constant LIQUIDATION_THRESHOLD = 11000; // 110%
    uint256 public constant LIQUIDATION_PENALTY = 500;     // 5%
    uint256 public constant LIMIT_MULTIPLIER_MIN = 200;    // 2x
    uint256 public constant LIMIT_MULTIPLIER_MAX = 500;    // 5x
    uint256 public constant RATE_DISCOUNT_MAX = 300;       // 3% max discount

    // Events
    event HybridLoanCreated(
        uint256 indexed loanId,
        address indexed borrower,
        uint256 loanAmount,
        uint256 collateralAmount,
        uint256 collateralRatio
    );
    event CollateralAdded(uint256 indexed loanId, uint256 amount);
    event CollateralWithdrawn(uint256 indexed loanId, uint256 amount);
    event HybridLoanRepaid(uint256 indexed loanId, address indexed borrower, uint256 amount);
    event LoanLiquidated(uint256 indexed loanId, address indexed liquidator, uint256 collateralSeized);

    constructor(address _lendingPool, address _reputationNFT) Ownable(msg.sender) {
        lendingPool = LendingPool(payable(_lendingPool));
        reputationNFT = ReputationNFT(_reputationNFT);
        _loanIdCounter = 1;
    }

    /**
     * @dev Borrow with collateral to get better terms
     * @param amount Amount to borrow
     * @param duration Loan duration in days
     * @param collateralRatio Desired collateral ratio (50-150%)
     */
    function borrowWithCollateral(
        uint256 amount,
        uint256 duration,
        uint256 collateralRatio
    ) external payable nonReentrant returns (uint256) {
        require(collateralRatio >= MIN_COLLATERAL_RATIO && collateralRatio <= MAX_COLLATERAL_RATIO,
            "Invalid collateral ratio");
        require(duration >= 7 && duration <= 365, "Invalid duration");

        // Check reputation
        uint256 reputation = reputationNFT.getReputationScore(msg.sender);
        require(reputation > 0, "No reputation NFT");

        // Calculate required collateral
        uint256 requiredCollateral = (amount * collateralRatio) / 10000;
        require(msg.value >= requiredCollateral, "Insufficient collateral");

        // Calculate boosted borrowing limit
        uint256 baseLimitMultiplier = LIMIT_MULTIPLIER_MIN + 
            ((collateralRatio - MIN_COLLATERAL_RATIO) * (LIMIT_MULTIPLIER_MAX - LIMIT_MULTIPLIER_MIN)) / 
            (MAX_COLLATERAL_RATIO - MIN_COLLATERAL_RATIO);
        
        uint256 baseLimit = lendingPool.getBorrowingLimit(msg.sender);
        uint256 boostedLimit = (baseLimit * baseLimitMultiplier) / 100;
        
        require(amount <= boostedLimit, "Amount exceeds boosted limit");

        // Calculate discounted interest rate
        uint256 baseRate = lendingPool.getInterestRate(msg.sender);
        uint256 rateDiscount = (collateralRatio * RATE_DISCOUNT_MAX) / MAX_COLLATERAL_RATIO;
        uint256 discountedRate = baseRate > rateDiscount ? baseRate - rateDiscount : lendingPool.MIN_RATE();

        uint256 loanId = _loanIdCounter++;
        hybridLoans[loanId] = HybridLoan({
            borrower: msg.sender,
            loanAmount: amount,
            collateralAmount: requiredCollateral,
            collateralRatio: collateralRatio,
            collateralToken: address(0), // ETH
            interestRate: discountedRate,
            startTime: block.timestamp,
            duration: duration * 1 days,
            amountRepaid: 0,
            active: true,
            liquidated: false
        });

        borrowerHybridLoans[msg.sender].push(loanId);

        // Transfer borrowed amount to borrower
        (bool success, ) = msg.sender.call{value: amount}("");
        require(success, "Transfer failed");

        // Return excess collateral
        if (msg.value > requiredCollateral) {
            (bool refundSuccess, ) = msg.sender.call{value: msg.value - requiredCollateral}("");
            require(refundSuccess, "Refund failed");
        }

        emit HybridLoanCreated(loanId, msg.sender, amount, requiredCollateral, collateralRatio);

        return loanId;
    }

    /**
     * @dev Add collateral to existing loan
     * @param loanId ID of the loan
     */
    function addCollateral(uint256 loanId) external payable nonReentrant {
        HybridLoan storage loan = hybridLoans[loanId];
        require(loan.active, "Loan is not active");
        require(loan.borrower == msg.sender, "Not the borrower");
        require(msg.value > 0, "Must send collateral");

        loan.collateralAmount += msg.value;
        loan.collateralRatio = (loan.collateralAmount * 10000) / loan.loanAmount;

        emit CollateralAdded(loanId, msg.value);
    }

    /**
     * @dev Withdraw excess collateral
     * @param loanId ID of the loan
     * @param amount Amount to withdraw
     */
    function withdrawExcessCollateral(uint256 loanId, uint256 amount) external nonReentrant {
        HybridLoan storage loan = hybridLoans[loanId];
        require(loan.active, "Loan is not active");
        require(loan.borrower == msg.sender, "Not the borrower");

        uint256 totalOwed = _calculateTotalOwed(loanId);
        uint256 remainingDebt = totalOwed - loan.amountRepaid;
        uint256 minCollateral = (remainingDebt * LIQUIDATION_THRESHOLD) / 10000;

        require(loan.collateralAmount - amount >= minCollateral, "Would undercollateralize loan");

        loan.collateralAmount -= amount;
        loan.collateralRatio = (loan.collateralAmount * 10000) / loan.loanAmount;

        (bool success, ) = msg.sender.call{value: amount}("");
        require(success, "Withdrawal failed");

        emit CollateralWithdrawn(loanId, amount);
    }

    /**
     * @dev Repay hybrid loan
     * @param loanId ID of the loan
     */
    function repayHybridLoan(uint256 loanId) external payable nonReentrant {
        HybridLoan storage loan = hybridLoans[loanId];
        require(loan.active, "Loan is not active");
        require(msg.sender == loan.borrower, "Not the borrower");
        require(msg.value > 0, "Must send payment");

        uint256 totalOwed = _calculateTotalOwed(loanId);
        uint256 payment = msg.value;

        // Cap payment at total owed
        if (payment > totalOwed - loan.amountRepaid) {
            payment = totalOwed - loan.amountRepaid;
        }

        loan.amountRepaid += payment;

        // Check if fully repaid
        if (loan.amountRepaid >= totalOwed) {
            loan.active = false;

            // Return collateral to borrower
            uint256 collateralToReturn = loan.collateralAmount;
            loan.collateralAmount = 0;

            (bool collateralSuccess, ) = msg.sender.call{value: collateralToReturn}("");
            require(collateralSuccess, "Collateral return failed");

            // Reputation boost for repayment
            reputationNFT.updateReputation(msg.sender, 40);

            emit HybridLoanRepaid(loanId, msg.sender, loan.amountRepaid);
        }

        // Return excess payment
        if (msg.value > payment) {
            (bool refundSuccess, ) = msg.sender.call{value: msg.value - payment}("");
            require(refundSuccess, "Refund failed");
        }
    }

    /**
     * @dev Liquidate undercollateralized loan
     * @param loanId ID of the loan to liquidate
     */
    function liquidate(uint256 loanId) external nonReentrant {
        HybridLoan storage loan = hybridLoans[loanId];
        require(loan.active, "Loan is not active");
        require(!loan.liquidated, "Already liquidated");

        // Check if loan is undercollateralized
        require(checkLiquidationStatus(loanId), "Loan is not liquidatable");

        loan.active = false;
        loan.liquidated = true;

        // Calculate liquidation amounts
        uint256 totalOwed = _calculateTotalOwed(loanId);
        uint256 remainingDebt = totalOwed - loan.amountRepaid;
        uint256 penalty = (loan.collateralAmount * LIQUIDATION_PENALTY) / 10000;
        
        // Seize collateral
        uint256 collateralSeized = loan.collateralAmount;
        loan.collateralAmount = 0;

        // Severe reputation penalty for liquidation
        reputationNFT.updateReputation(loan.borrower, -150);

        // Transfer collateral to liquidator (with penalty going to protocol)
        (bool liquidatorSuccess, ) = msg.sender.call{value: remainingDebt}("");
        require(liquidatorSuccess, "Liquidator payment failed");

        emit LoanLiquidated(loanId, msg.sender, collateralSeized);
    }

    /**
     * @dev Check if loan can be liquidated
     * @param loanId ID of the loan
     * @return Boolean indicating if liquidatable
     */
    function checkLiquidationStatus(uint256 loanId) public view returns (bool) {
        HybridLoan memory loan = hybridLoans[loanId];
        
        if (!loan.active || loan.liquidated) {
            return false;
        }

        uint256 totalOwed = _calculateTotalOwed(loanId);
        uint256 remainingDebt = totalOwed - loan.amountRepaid;
        uint256 currentRatio = (loan.collateralAmount * 10000) / remainingDebt;

        return currentRatio < LIQUIDATION_THRESHOLD;
    }

    /**
     * @dev Calculate total amount owed for a hybrid loan
     * @param loanId ID of the loan
     */
    function _calculateTotalOwed(uint256 loanId) internal view returns (uint256) {
        HybridLoan memory loan = hybridLoans[loanId];
        
        uint256 interest = (loan.loanAmount * loan.interestRate * loan.duration) / (365 days * 10000);
        return loan.loanAmount + interest;
    }

    /**
     * @dev Get hybrid loan details
     * @param loanId ID of the loan
     */
    function getHybridLoan(uint256 loanId) external view returns (HybridLoan memory) {
        return hybridLoans[loanId];
    }

    /**
     * @dev Get all hybrid loans for a borrower
     * @param borrower Address of the borrower
     */
    function getBorrowerHybridLoans(address borrower) external view returns (uint256[] memory) {
        return borrowerHybridLoans[borrower];
    }

    /**
     * @dev Get boosted borrowing limit with collateral
     * @param borrower Address of borrower
     * @param collateralRatio Proposed collateral ratio
     */
    function getBoostedLimit(address borrower, uint256 collateralRatio) external view returns (uint256) {
        uint256 baseLimitMultiplier = LIMIT_MULTIPLIER_MIN + 
            ((collateralRatio - MIN_COLLATERAL_RATIO) * (LIMIT_MULTIPLIER_MAX - LIMIT_MULTIPLIER_MIN)) / 
            (MAX_COLLATERAL_RATIO - MIN_COLLATERAL_RATIO);
        
        uint256 baseLimit = lendingPool.getBorrowingLimit(borrower);
        return (baseLimit * baseLimitMultiplier) / 100;
    }

    /**
     * @dev Get discounted interest rate with collateral
     * @param borrower Address of borrower
     * @param collateralRatio Proposed collateral ratio
     */
    function getDiscountedRate(address borrower, uint256 collateralRatio) external view returns (uint256) {
        uint256 baseRate = lendingPool.getInterestRate(borrower);
        uint256 rateDiscount = (collateralRatio * RATE_DISCOUNT_MAX) / MAX_COLLATERAL_RATIO;
        return baseRate > rateDiscount ? baseRate - rateDiscount : lendingPool.MIN_RATE();
    }

    // Fallback to receive ETH
    receive() external payable {}
}
