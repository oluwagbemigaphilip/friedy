const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture } = require("@nomicfoundation/hardhat-toolbox/network-helpers");

describe("New Features - Integration Tests", function () {
    // Fixture to deploy all contracts including new ones
    async function deployAllContractsFixture() {
        const [owner, user1, user2, user3, user4] = await ethers.getSigners();

        // Deploy core contracts
        const ReputationNFT = await ethers.getContractFactory("ReputationNFT");
        const reputationNFT = await ReputationNFT.deploy();

        const TrustCircle = await ethers.getContractFactory("TrustCircle");
        const trustCircle = await TrustCircle.deploy(await reputationNFT.getAddress());

        const LendingPool = await ethers.getContractFactory("LendingPool");
        const lendingPool = await LendingPool.deploy(
            await reputationNFT.getAddress(),
            await trustCircle.getAddress()
        );

        // Deploy new contracts
        const LoanExtension = await ethers.getContractFactory("LoanExtension");
        const loanExtension = await LoanExtension.deploy(
            await lendingPool.getAddress(),
            await reputationNFT.getAddress()
        );

        const HybridLending = await ethers.getContractFactory("HybridLending");
        const hybridLending = await HybridLending.deploy(
            await lendingPool.getAddress(),
            await reputationNFT.getAddress()
        );

        const CreditDelegation = await ethers.getContractFactory("CreditDelegation");
        const creditDelegation = await CreditDelegation.deploy(
            await lendingPool.getAddress(),
            await reputationNFT.getAddress()
        );

        const GovernanceToken = await ethers.getContractFactory("GovernanceToken");
        const governanceToken = await GovernanceToken.deploy(await reputationNFT.getAddress());

        const FlashLoan = await ethers.getContractFactory("FlashLoan");
        const flashLoan = await FlashLoan.deploy(await lendingPool.getAddress());

        // Set up permissions
        await reputationNFT.setAuthorizedUpdater(await lendingPool.getAddress(), true);
        await reputationNFT.setAuthorizedUpdater(await trustCircle.getAddress(), true);
        await reputationNFT.setAuthorizedUpdater(await loanExtension.getAddress(), true);
        await reputationNFT.setAuthorizedUpdater(await hybridLending.getAddress(), true);

        return {
            reputationNFT,
            trustCircle,
            lendingPool,
            loanExtension,
            hybridLending,
            creditDelegation,
            governanceToken,
            flashLoan,
            owner,
            user1,
            user2,
            user3,
            user4,
        };
    }

    describe("LoanExtension", function () {
        it("Should allow loan extension with fee", async function () {
            const { lendingPool, loanExtension, reputationNFT, owner, user1, user2 } =
                await loadFixture(deployAllContractsFixture);

            // Setup: user1 deposits, user2 borrows
            await lendingPool.connect(user1).deposit({ value: ethers.parseEther("10") });
            await reputationNFT.mint(user2.address);
            await reputationNFT.setAuthorizedUpdater(owner.address, true);
            await reputationNFT.updateReputation(user2.address, 400);

            await lendingPool.connect(user2).borrow(ethers.parseEther("0.5"), 30);

            // Get extension fee
            const fee = await loanExtension.getExtensionFee(1);
            expect(fee).to.be.greaterThan(0);

            // Request extension
            const scoreBefore = await reputationNFT.getReputationScore(user2.address);
            await loanExtension.connect(user2).requestExtension(1, 30, { value: fee });
            const scoreAfter = await reputationNFT.getReputationScore(user2.address);

            expect(scoreAfter).to.equal(scoreBefore + BigInt(10)); // Reputation bonus
            expect(await loanExtension.extensionCount(1)).to.equal(1);
        });

        it("Should enforce maximum extensions limit", async function () {
            const { lendingPool, loanExtension, reputationNFT, owner, user1, user2 } =
                await loadFixture(deployAllContractsFixture);

            await lendingPool.connect(user1).deposit({ value: ethers.parseEther("10") });
            await reputationNFT.mint(user2.address);
            await reputationNFT.setAuthorizedUpdater(owner.address, true);
            await reputationNFT.updateReputation(user2.address, 400);

            await lendingPool.connect(user2).borrow(ethers.parseEther("0.5"), 30);

            // First extension
            let fee = await loanExtension.getExtensionFee(1);
            await loanExtension.connect(user2).requestExtension(1, 30, { value: fee });

            // Second extension
            fee = await loanExtension.getExtensionFee(1);
            await loanExtension.connect(user2).requestExtension(1, 30, { value: fee });

            // Third extension should fail
            fee = await loanExtension.getExtensionFee(1);
            await expect(
                loanExtension.connect(user2).requestExtension(1, 30, { value: fee })
            ).to.be.revertedWith("Maximum extensions reached");
        });
    });

    describe("HybridLending", function () {
        it("Should allow borrowing with collateral for better terms", async function () {
            const { hybridLending, lendingPool, reputationNFT, owner, user1 } =
                await loadFixture(deployAllContractsFixture);

            await reputationNFT.mint(user1.address);
            await reputationNFT.setAuthorizedUpdater(owner.address, true);
            await reputationNFT.updateReputation(user1.address, 400);

            // Check base borrowing limit
            const baseLimit = await lendingPool.getBorrowingLimit(user1.address);

            // Check boosted limit with 100% collateral
            const boostedLimit = await hybridLending.getBoostedLimit(user1.address, 10000);
            expect(boostedLimit).to.be.greaterThan(baseLimit);

            // Borrow with collateral
            const amount = ethers.parseEther("0.5");
            const collateralRatio = 10000; // 100%
            const requiredCollateral = (amount * BigInt(collateralRatio)) / BigInt(10000);

            await hybridLending.connect(user1).borrowWithCollateral(
                amount,
                30,
                collateralRatio,
                { value: requiredCollateral }
            );

            const loan = await hybridLending.getHybridLoan(1);
            expect(loan.loanAmount).to.equal(amount);
            expect(loan.collateralAmount).to.equal(requiredCollateral);
        });

        it("Should allow adding collateral to existing loan", async function () {
            const { hybridLending, reputationNFT, owner, user1 } =
                await loadFixture(deployAllContractsFixture);

            await reputationNFT.mint(user1.address);
            await reputationNFT.setAuthorizedUpdater(owner.address, true);
            await reputationNFT.updateReputation(user1.address, 400);

            const amount = ethers.parseEther("0.5");
            const collateralRatio = 10000;
            const requiredCollateral = (amount * BigInt(collateralRatio)) / BigInt(10000);

            await hybridLending.connect(user1).borrowWithCollateral(
                amount,
                30,
                collateralRatio,
                { value: requiredCollateral }
            );

            // Add more collateral
            const additionalCollateral = ethers.parseEther("0.1");
            await hybridLending.connect(user1).addCollateral(1, { value: additionalCollateral });

            const loan = await hybridLending.getHybridLoan(1);
            expect(loan.collateralAmount).to.equal(requiredCollateral + additionalCollateral);
        });

        it("Should return collateral on loan repayment", async function () {
            const { hybridLending, reputationNFT, owner, user1 } =
                await loadFixture(deployAllContractsFixture);

            await reputationNFT.mint(user1.address);
            await reputationNFT.setAuthorizedUpdater(owner.address, true);
            await reputationNFT.updateReputation(user1.address, 400);

            const amount = ethers.parseEther("0.5");
            const collateralRatio = 10000;
            const requiredCollateral = (amount * BigInt(collateralRatio)) / BigInt(10000);

            const balanceBefore = await ethers.provider.getBalance(user1.address);

            await hybridLending.connect(user1).borrowWithCollateral(
                amount,
                30,
                collateralRatio,
                { value: requiredCollateral }
            );

            // Repay loan (approximate total owed)
            const repayAmount = ethers.parseEther("0.52");
            await hybridLending.connect(user1).repayHybridLoan(1, { value: repayAmount });

            const loan = await hybridLending.getHybridLoan(1);
            expect(loan.active).to.be.false;
            expect(loan.collateralAmount).to.equal(0);
        });
    });

    describe("CreditDelegation", function () {
        it("Should allow delegating credit to trusted address", async function () {
            const { creditDelegation, reputationNFT, owner, user1, user2 } =
                await loadFixture(deployAllContractsFixture);

            // Setup user1 with high reputation
            await reputationNFT.mint(user1.address);
            await reputationNFT.setAuthorizedUpdater(owner.address, true);
            await reputationNFT.updateReputation(user1.address, 400); // Gold tier

            // Setup user2 with basic reputation
            await reputationNFT.mint(user2.address);

            // Delegate credit
            const delegateAmount = ethers.parseEther("0.5");
            await creditDelegation.connect(user1).delegateCredit(
                user2.address,
                delegateAmount,
                30 // 30 days
            );

            const available = await creditDelegation.getDelegatedAmount(user1.address, user2.address);
            expect(available).to.equal(delegateAmount);
        });

        it("Should prevent delegation with insufficient reputation", async function () {
            const { creditDelegation, reputationNFT, user1, user2 } =
                await loadFixture(deployAllContractsFixture);

            // User1 has low reputation (100 initial)
            await reputationNFT.mint(user1.address);
            await reputationNFT.mint(user2.address);

            await expect(
                creditDelegation.connect(user1).delegateCredit(
                    user2.address,
                    ethers.parseEther("0.5"),
                    30
                )
            ).to.be.revertedWith("Insufficient reputation to delegate");
        });

        it("Should allow revoking delegation", async function () {
            const { creditDelegation, reputationNFT, owner, user1, user2 } =
                await loadFixture(deployAllContractsFixture);

            await reputationNFT.mint(user1.address);
            await reputationNFT.setAuthorizedUpdater(owner.address, true);
            await reputationNFT.updateReputation(user1.address, 400);
            await reputationNFT.mint(user2.address);

            await creditDelegation.connect(user1).delegateCredit(
                user2.address,
                ethers.parseEther("0.5"),
                30
            );

            const delegationId = await creditDelegation.activeDelegations(user1.address, user2.address);
            await creditDelegation.connect(user1).revokeDelegation(delegationId);

            const available = await creditDelegation.getDelegatedAmount(user1.address, user2.address);
            expect(available).to.equal(0);
        });
    });

    describe("GovernanceToken", function () {
        it("Should allow staking tokens for voting power", async function () {
            const { governanceToken, owner } = await loadFixture(deployAllContractsFixture);

            const stakeAmount = ethers.parseEther("1000");

            // Transfer tokens to test with
            await governanceToken.transfer(owner.address, stakeAmount);

            await governanceToken.stake(stakeAmount);

            const stakeInfo = await governanceToken.stakes(owner.address);
            expect(stakeInfo.amount).to.equal(stakeAmount);
            expect(stakeInfo.votingPower).to.be.greaterThan(stakeAmount); // 1.2x bonus
        });

        it("Should create and vote on proposal", async function () {
            const { governanceToken, owner, user1 } = await loadFixture(deployAllContractsFixture);

            // Stake enough tokens to propose
            const stakeAmount = ethers.parseEther("2000");
            await governanceToken.stake(stakeAmount);

            // Create proposal
            const proposalId = await governanceToken.createProposal(
                "Test Proposal",
                "0x"
            );

            // Vote on proposal
            await governanceToken.vote(1, true);

            const hasVoted = await governanceToken.hasVoted(1, owner.address);
            expect(hasVoted).to.be.true;
        });

        it("Should enforce proposal threshold", async function () {
            const { governanceToken, user1 } = await loadFixture(deployAllContractsFixture);

            // User1 has no staked tokens
            await expect(
                governanceToken.connect(user1).createProposal("Test", "0x")
            ).to.be.revertedWith("Insufficient voting power to propose");
        });
    });

    describe("FlashLoan", function () {
        it("Should calculate correct flash loan fee", async function () {
            const { flashLoan } = await loadFixture(deployAllContractsFixture);

            const amount = ethers.parseEther("10");
            const fee = await flashLoan.flashFee(amount);

            const expectedFee = (amount * BigInt(9)) / BigInt(10000); // 0.09%
            expect(fee).to.equal(expectedFee);
        });

        it("Should show available flash loan liquidity", async function () {
            const { flashLoan, lendingPool, user1 } = await loadFixture(deployAllContractsFixture);

            // Deposit liquidity
            await lendingPool.connect(user1).deposit({ value: ethers.parseEther("10") });

            const maxLoan = await flashLoan.maxFlashLoan();
            expect(maxLoan).to.be.greaterThan(0);
        });
    });

    describe("Full User Journey with New Features", function () {
        it("Should complete hybrid loan with extension", async function () {
            const {
                hybridLending,
                loanExtension,
                reputationNFT,
                owner,
                user1
            } = await loadFixture(deployAllContractsFixture);

            // Setup
            await reputationNFT.mint(user1.address);
            await reputationNFT.setAuthorizedUpdater(owner.address, true);
            await reputationNFT.updateReputation(user1.address, 400);

            // Borrow with collateral
            const amount = ethers.parseEther("0.5");
            const collateralRatio = 10000;
            const requiredCollateral = (amount * BigInt(collateralRatio)) / BigInt(10000);

            await hybridLending.connect(user1).borrowWithCollateral(
                amount,
                30,
                collateralRatio,
                { value: requiredCollateral }
            );

            const loan = await hybridLending.getHybridLoan(1);
            expect(loan.active).to.be.true;

            // Later, repay the loan
            const repayAmount = ethers.parseEther("0.52");
            await hybridLending.connect(user1).repayHybridLoan(1, { value: repayAmount });

            const repaidLoan = await hybridLending.getHybridLoan(1);
            expect(repaidLoan.active).to.be.false;
        });
    });
});
