import { useState, useEffect } from 'react';
import './Leaderboard.css';

function Leaderboard({ contracts, account }) {
    const [leaderboardData, setLeaderboardData] = useState({
        topBorrowers: [],
        topLenders: [],
        topCircles: []
    });
    const [loading, setLoading] = useState(true);
    const [activeCategory, setActiveCategory] = useState('reputation');

    useEffect(() => {
        if (contracts) {
            loadLeaderboardData();
        }
    }, [contracts]);

    const loadLeaderboardData = async () => {
        try {
            setLoading(true);

            // In a real implementation, you would fetch this data from a subgraph or backend
            // For demo purposes, we'll create mock data

            const mockTopBorrowers = [
                { address: '0x1234...5678', reputation: 950, tier: 'Diamond', loansCompleted: 15 },
                { address: '0xabcd...efgh', reputation: 820, tier: 'Platinum', loansCompleted: 12 },
                { address: '0x9876...4321', reputation: 680, tier: 'Gold', loansCompleted: 8 },
                { address: '0xfed...cba9', reputation: 450, tier: 'Silver', loansCompleted: 5 },
                { address: '0x1111...2222', reputation: 320, tier: 'Silver', loansCompleted: 3 },
            ];

            const mockTopLenders = [
                { address: '0xaaaa...bbbb', deposited: '15.5', earned: '0.85' },
                { address: '0xcccc...dddd', deposited: '12.3', earned: '0.62' },
                { address: '0xeeee...ffff', deposited: '8.7', earned: '0.45' },
                { address: '0x3333...4444', deposited: '6.2', earned: '0.31' },
                { address: '0x5555...6666', deposited: '4.8', earned: '0.24' },
            ];

            const mockTopCircles = [
                { id: 1, name: 'Elite DeFi', members: 12, totalReputation: 8500 },
                { id: 2, name: 'Crypto Veterans', members: 10, totalReputation: 7200 },
                { id: 3, name: 'Diamond Hands', members: 8, totalReputation: 6400 },
                { id: 4, name: 'Trust Network', members: 6, totalReputation: 3800 },
                { id: 5, name: 'Builders Circle', members: 5, totalReputation: 2900 },
            ];

            setLeaderboardData({
                topBorrowers: mockTopBorrowers,
                topLenders: mockTopLenders,
                topCircles: mockTopCircles
            });

            setLoading(false);
        } catch (error) {
            console.error('Error loading leaderboard:', error);
            setLoading(false);
        }
    };

    const getTierColor = (tier) => {
        const colors = {
            'Diamond': '#B9F2FF',
            'Platinum': '#E5E4E2',
            'Gold': '#FFD700',
            'Silver': '#C0C0C0',
            'Bronze': '#CD7F32'
        };
        return colors[tier] || '#fff';
    };

    const getRankEmoji = (index) => {
        if (index === 0) return '🥇';
        if (index === 1) return '🥈';
        if (index === 2) return '🥉';
        return `${index + 1}.`;
    };

    if (loading) {
        return <div className="loading">Loading leaderboards...</div>;
    }

    return (
        <div className="leaderboard fade-in">
            <h2 className="section-title">🏆 Leaderboards</h2>

            {/* Category Tabs */}
            <div className="leaderboard-tabs">
                <button
                    className={`tab ${activeCategory === 'reputation' ? 'active' : ''}`}
                    onClick={() => setActiveCategory('reputation')}
                >
                    Top Borrowers
                </button>
                <button
                    className={`tab ${activeCategory === 'lenders' ? 'active' : ''}`}
                    onClick={() => setActiveCategory('lenders')}
                >
                    Top Lenders
                </button>
                <button
                    className={`tab ${activeCategory === 'circles' ? 'active' : ''}`}
                    onClick={() => setActiveCategory('circles')}
                >
                    Top Circles
                </button>
            </div>

            {/* Leaderboard Content */}
            <div className="leaderboard-content">
                {activeCategory === 'reputation' && (
                    <div className="leaderboard-list">
                        <div className="list-header">
                            <span>Rank</span>
                            <span>Address</span>
                            <span>Tier</span>
                            <span>Reputation</span>
                            <span>Loans</span>
                        </div>
                        {leaderboardData.topBorrowers.map((user, index) => (
                            <div
                                key={index}
                                className={`list-item ${user.address.includes(account?.slice(2, 6)) ? 'highlight' : ''}`}
                            >
                                <span className="rank">{getRankEmoji(index)}</span>
                                <span className="address">{user.address}</span>
                                <span className="tier" style={{ color: getTierColor(user.tier) }}>
                                    {user.tier}
                                </span>
                                <span className="reputation gradient-text">{user.reputation}</span>
                                <span className="loans">{user.loansCompleted}</span>
                            </div>
                        ))}
                    </div>
                )}

                {activeCategory === 'lenders' && (
                    <div className="leaderboard-list">
                        <div className="list-header">
                            <span>Rank</span>
                            <span>Address</span>
                            <span>Deposited</span>
                            <span>Earned</span>
                        </div>
                        {leaderboardData.topLenders.map((lender, index) => (
                            <div
                                key={index}
                                className={`list-item ${lender.address.includes(account?.slice(2, 6)) ? 'highlight' : ''}`}
                            >
                                <span className="rank">{getRankEmoji(index)}</span>
                                <span className="address">{lender.address}</span>
                                <span className="deposited gradient-text">{lender.deposited} ETH</span>
                                <span className="earned">{lender.earned} ETH</span>
                            </div>
                        ))}
                    </div>
                )}

                {activeCategory === 'circles' && (
                    <div className="leaderboard-list">
                        <div className="list-header">
                            <span>Rank</span>
                            <span>Circle Name</span>
                            <span>Members</span>
                            <span>Total Reputation</span>
                        </div>
                        {leaderboardData.topCircles.map((circle, index) => (
                            <div key={index} className="list-item">
                                <span className="rank">{getRankEmoji(index)}</span>
                                <span className="circle-name">{circle.name}</span>
                                <span className="members">{circle.members}</span>
                                <span className="reputation gradient-text">{circle.totalReputation}</span>
                            </div>
                        ))}
                    </div>
                )}
            </div>

            {/* User Rank Info */}
            <div className="user-rank-info">
                <p>🎯 Your current rank: <span className="gradient-text">Climb the leaderboard by completing loans and building reputation!</span></p>
            </div>
        </div>
    );
}

export default Leaderboard;
