const hre = require("hardhat");

async function main() {
    console.log("🚀 Deploying TrustCircle contracts...\\n");

    // Get deployer account
    const [deployer] = await hre.ethers.getSigners();
    console.log("Deploying with account:", deployer.address);
    console.log("Account balance:", (await hre.ethers.provider.getBalance(deployer.address)).toString(), "\\n");

    // Deploy ReputationNFT
    console.log("📝 Deploying ReputationNFT...");
    const ReputationNFT = await hre.ethers.getContractFactory("ReputationNFT");
    const reputationNFT = await ReputationNFT.deploy();
    await reputationNFT.waitForDeployment();
    const reputationNFTAddress = await reputationNFT.getAddress();
    console.log("✅ ReputationNFT deployed to:", reputationNFTAddress, "\\n");

    // Deploy TrustCircle
    console.log("📝 Deploying TrustCircle...");
    const TrustCircle = await hre.ethers.getContractFactory("TrustCircle");
    const trustCircle = await TrustCircle.deploy(reputationNFTAddress);
    await trustCircle.waitForDeployment();
    const trustCircleAddress = await trustCircle.getAddress();
    console.log("✅ TrustCircle deployed to:", trustCircleAddress, "\\n");

    // Deploy LendingPool
    console.log("📝 Deploying LendingPool...");
    const LendingPool = await hre.ethers.getContractFactory("LendingPool");
    const lendingPool = await LendingPool.deploy(reputationNFTAddress, trustCircleAddress);
    await lendingPool.waitForDeployment();
    const lendingPoolAddress = await lendingPool.getAddress();
    console.log("✅ LendingPool deployed to:", lendingPoolAddress, "\\n");

    // Deploy AchievementBadges
    console.log("📝 Deploying AchievementBadges...");
    const AchievementBadges = await hre.ethers.getContractFactory("AchievementBadges");
    const achievementBadges = await AchievementBadges.deploy(reputationNFTAddress);
    await achievementBadges.waitForDeployment();
    const achievementBadgesAddress = await achievementBadges.getAddress();
    console.log("✅ AchievementBadges deployed to:", achievementBadgesAddress, "\\n");

    // Deploy ReferralSystem
    console.log("📝 Deploying ReferralSystem...");
    const ReferralSystem = await hre.ethers.getContractFactory("ReferralSystem");
    const referralSystem = await ReferralSystem.deploy(reputationNFTAddress);
    await referralSystem.waitForDeployment();
    const referralSystemAddress = await referralSystem.getAddress();
    console.log("✅ ReferralSystem deployed to:", referralSystemAddress, "\\n");

    // Deploy EmergencyWithdraw
    console.log("📝 Deploying EmergencyWithdraw...");
    const EmergencyWithdraw = await hre.ethers.getContractFactory("EmergencyWithdraw");
    const emergencyWithdraw = await EmergencyWithdraw.deploy(lendingPoolAddress, reputationNFTAddress);
    await emergencyWithdraw.waitForDeployment();
    const emergencyWithdrawAddress = await emergencyWithdraw.getAddress();
    console.log("✅ EmergencyWithdraw deployed to:", emergencyWithdrawAddress, "\\n");

    // Deploy NEW contracts
    console.log("📝 Deploying LoanExtension...");
    const LoanExtension = await hre.ethers.getContractFactory("LoanExtension");
    const loanExtension = await LoanExtension.deploy(lendingPoolAddress, reputationNFTAddress);
    await loanExtension.waitForDeployment();
    const loanExtensionAddress = await loanExtension.getAddress();
    console.log("✅ LoanExtension deployed to:", loanExtensionAddress, "\\n");

    console.log("📝 Deploying HybridLending...");
    const HybridLending = await hre.ethers.getContractFactory("HybridLending");
    const hybridLending = await HybridLending.deploy(lendingPoolAddress, reputationNFTAddress);
    await hybridLending.waitForDeployment();
    const hybridLendingAddress = await hybridLending.getAddress();
    console.log("✅ HybridLending deployed to:", hybridLendingAddress, "\\n");

    console.log("📝 Deploying CreditDelegation...");
    const CreditDelegation = await hre.ethers.getContractFactory("CreditDelegation");
    const creditDelegation = await CreditDelegation.deploy(lendingPoolAddress, reputationNFTAddress);
    await creditDelegation.waitForDeployment();
    const creditDelegationAddress = await creditDelegation.getAddress();
    console.log("✅ CreditDelegation deployed to:", creditDelegationAddress, "\\n");

    console.log("📝 Deploying GovernanceToken...");
    const GovernanceToken = await hre.ethers.getContractFactory("GovernanceToken");
    const governanceToken = await GovernanceToken.deploy(reputationNFTAddress);
    await governanceToken.waitForDeployment();
    const governanceTokenAddress = await governanceToken.getAddress();
    console.log("✅ GovernanceToken deployed to:", governanceTokenAddress, "\\n");

    console.log("📝 Deploying FlashLoan...");
    const FlashLoan = await hre.ethers.getContractFactory("FlashLoan");
    const flashLoan = await FlashLoan.deploy(lendingPoolAddress);
    await flashLoan.waitForDeployment();
    const flashLoanAddress = await flashLoan.getAddress();
    console.log("✅ FlashLoan deployed to:", flashLoanAddress, "\\n");

    // Set up permissions
    console.log("🔐 Setting up permissions...");

    // Authorize LendingPool to update reputation
    await reputationNFT.setAuthorizedUpdater(lendingPoolAddress, true);
    console.log("✅ LendingPool authorized to update reputation");

    // Authorize TrustCircle to update reputation
    await reputationNFT.setAuthorizedUpdater(trustCircleAddress, true);
    console.log("✅ TrustCircle authorized to update reputation");

    // Authorize AchievementBadges to update reputation
    await reputationNFT.setAuthorizedUpdater(achievementBadgesAddress, true);
    console.log("✅ AchievementBadges authorized to update reputation");

    // Authorize ReferralSystem to update reputation
    await reputationNFT.setAuthorizedUpdater(referralSystemAddress, true);
    console.log("✅ ReferralSystem authorized to update reputation");

    // Authorize LoanExtension to update reputation
    await reputationNFT.setAuthorizedUpdater(loanExtensionAddress, true);
    console.log("✅ LoanExtension authorized to update reputation");

    // Authorize HybridLending to update reputation
    await reputationNFT.setAuthorizedUpdater(hybridLendingAddress, true);
    console.log("✅ HybridLending authorized to update reputation\\n");

    // Save deployment addresses
    const deployment = {
        network: hre.network.name,
        deployer: deployer.address,
        timestamp: new Date().toISOString(),
        contracts: {
            ReputationNFT: reputationNFTAddress,
            TrustCircle: trustCircleAddress,
            LendingPool: lendingPoolAddress,
            AchievementBadges: achievementBadgesAddress,
            ReferralSystem: referralSystemAddress,
            EmergencyWithdraw: emergencyWithdrawAddress,
            // New Contracts
            LoanExtension: loanExtensionAddress,
            HybridLending: hybridLendingAddress,
            CreditDelegation: creditDelegationAddress,
            GovernanceToken: governanceTokenAddress,
            FlashLoan: flashLoanAddress,
        },
    };

    console.log("📦 Deployment Summary:");
    console.log(JSON.stringify(deployment, null, 2));

    const fs = require("fs");
    const path = require("path");

    // Create deployments directory if it doesn't exist
    const deploymentsDir = path.join(__dirname, "..", "deployments");
    if (!fs.existsSync(deploymentsDir)) {
        fs.mkdirSync(deploymentsDir);
    }

    // Save deployment info
    const deploymentPath = path.join(deploymentsDir, `${hre.network.name}.json`);
    fs.writeFileSync(deploymentPath, JSON.stringify(deployment, null, 2));
    console.log(`\\n💾 Deployment info saved to: ${deploymentPath}`);

    console.log("\\n✨ Deployment complete! ✨");
}

main()
    .then(() => process.exit(0))
    .catch((error) => {
        console.error(error);
        process.exit(1);
    });
