import { useState, useEffect } from 'react';
import './AnalyticsDashboard.css';

function AnalyticsDashboard({ contracts, account }) {
    const [protocolStats, setProtocolStats] = useState(null);
    const [userStats, setUserStats] = useState(null);
    const [loading, setLoading] = useState(true);

    useEffect(() => {
        if (contracts && account) {
            loadDashboardData();
        }
    }, [contracts, account]);

    const loadDashboardData = async () => {
        try {
            setLoading(true);

            // Load protocol-wide metrics
            const totalLiquidity = await contracts.lendingPool.totalLiquidity();
            const totalBorrowed = await contracts.lendingPool.totalBorrowed();
            const utilization = totalLiquidity > 0
                ? (Number(totalBorrowed) / Number(totalLiquidity)) * 100
                : 0;

            // Load user metrics
            const lenderInfo = await contracts.lendingPool.lenders(account);
            const reputationScore = await contracts.reputationNFT.getReputationScore(account);
            const borrowingLimit = await contracts.lendingPool.getBorrowingLimit(account);
            const trustScore = await contracts.trustCircle.getTrustScore(account);

            setProtocolStats({
                tvl: (Number(totalLiquidity) / 1e18).toFixed(2),
                borrowed: (Number(totalBorrowed) / 1e18).toFixed(2),
                utilization: utilization.toFixed(2),
                availableLiquidity: ((Number(totalLiquidity) - Number(totalBorrowed)) / 1e18).toFixed(2)
            });

            setUserStats({
                deposited: (Number(lenderInfo.deposited) / 1e18).toFixed(4),
                earned: (Number(lenderInfo.earned) / 1e18).toFixed(4),
                reputation: Number(reputationScore),
                borrowingLimit: (Number(borrowingLimit) / 1e18).toFixed(4),
                trustScore: Number(trustScore)
            });

            setLoading(false);
        } catch (error) {
            console.error('Error loading dashboard data:', error);
            setLoading(false);
        }
    };

    if (loading) {
        return <div className="loading">Loading analytics...</div>;
    }

    return (
        <div className="analytics-dashboard fade-in">
            <h2 className="section-title">📊 Analytics Dashboard</h2>

            {/* Protocol Stats */}
            <div className="stats-section">
                <h3>Protocol Overview</h3>
                <div className="stats-grid">
                    <div className="stat-box">
                        <div className="stat-icon">💰</div>
                        <div className="stat-content">
                            <span className="stat-label">Total Value Locked</span>
                            <span className="stat-value gradient-text">{protocolStats.tvl} ETH</span>
                        </div>
                    </div>

                    <div className="stat-box">
                        <div className="stat-icon">📈</div>
                        <div className="stat-content">
                            <span className="stat-label">Total Borrowed</span>
                            <span className="stat-value">{protocolStats.borrowed} ETH</span>
                        </div>
                    </div>

                    <div className="stat-box">
                        <div className="stat-icon">⚡</div>
                        <div className="stat-content">
                            <span className="stat-label">Utilization Rate</span>
                            <span className="stat-value">{protocolStats.utilization}%</span>
                        </div>
                    </div>

                    <div className="stat-box">
                        <div className="stat-icon">💧</div>
                        <div className="stat-content">
                            <span className="stat-label">Available Liquidity</span>
                            <span className="stat-value">{protocolStats.availableLiquidity} ETH</span>
                        </div>
                    </div>
                </div>
            </div>

            {/* User Stats */}
            <div className="stats-section">
                <h3>Your Performance</h3>
                <div className="stats-grid">
                    <div className="stat-box">
                        <div className="stat-icon">🏦</div>
                        <div className="stat-content">
                            <span className="stat-label">Total Deposited</span>
                            <span className="stat-value gradient-text">{userStats.deposited} ETH</span>
                        </div>
                    </div>

                    <div className="stat-box">
                        <div className="stat-icon">💎</div>
                        <div className="stat-content">
                            <span className="stat-label">Reputation Score</span>
                            <span className="stat-value">{userStats.reputation}</span>
                        </div>
                    </div>

                    <div className="stat-box">
                        <div className="stat-icon">🎯</div>
                        <div className="stat-content">
                            <span className="stat-label">Borrowing Limit</span>
                            <span className="stat-value">{userStats.borrowingLimit} ETH</span>
                        </div>
                    </div>

                    <div className="stat-box">
                        <div className="stat-icon">🤝</div>
                        <div className="stat-content">
                            <span className="stat-label">Trust Score</span>
                            <span className="stat-value">{userStats.trustScore}</span>
                        </div>
                    </div>
                </div>
            </div>

            {/* Visual Progress Bars */}
            <div className="stats-section">
                <h3>Progress Metrics</h3>

                <div className="progress-container">
                    <div className="progress-label">
                        <span>Pool Utilization</span>
                        <span>{protocolStats.utilization}%</span>
                    </div>
                    <div className="progress-bar">
                        <div
                            className="progress-fill"
                            style={{ width: `${protocolStats.utilization}%`, background: 'linear-gradient(90deg, #667eea, #764ba2)' }}
                        ></div>
                    </div>
                </div>

                <div className="progress-container">
                    <div className="progress-label">
                        <span>Reputation Progress</span>
                        <span>{userStats.reputation}/1000</span>
                    </div>
                    <div className="progress-bar">
                        <div
                            className="progress-fill"
                            style={{ width: `${(userStats.reputation / 1000) * 100}%`, background: 'linear-gradient(90deg, #f093fb, #f5576c)' }}
                        ></div>
                    </div>
                </div>

                <div className="progress-container">
                    <div className="progress-label">
                        <span>Trust Score</span>
                        <span>{userStats.trustScore}/1000</span>
                    </div>
                    <div className="progress-bar">
                        <div
                            className="progress-fill"
                            style={{ width: `${(userStats.trustScore / 1000) * 100}%`, background: 'linear-gradient(90deg, #4facfe, #00f2fe)' }}
                        ></div>
                    </div>
                </div>
            </div>
        </div>
    );
}

export default AnalyticsDashboard;
