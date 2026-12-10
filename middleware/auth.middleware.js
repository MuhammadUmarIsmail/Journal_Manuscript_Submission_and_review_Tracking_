const jwt = require('jsonwebtoken');
const { sql, poolPromise } = require('../db');

const JWT_SECRET = process.env.JWT_SECRET || 'journal_fyp_super_secret_key_2026';

const protect = async (req, res, next) => {
    try {
        const authHeader = req.headers.authorization;
        if (!authHeader || !authHeader.startsWith('Bearer ')) {
            return res.status(401).json({ success: false, message: 'Authentication required' });
        }

        const token = authHeader.split(' ')[1];
        const decoded = jwt.verify(token, JWT_SECRET);

        const pool = await poolPromise;
        const result = await pool.request()
            .input('UserID', sql.Int, decoded.userId)
            .query(`
                SELECT UserID, FullName, Email, Role, Affiliation, ResearchDomain, Specialization, IsApproved
                FROM Users WHERE UserID = @UserID
            `);

        if (result.recordset.length === 0) {
            return res.status(401).json({ success: false, message: 'User no longer exists' });
        }

        const user = result.recordset[0];
        if (!user.IsApproved) {
            return res.status(403).json({ success: false, message: 'Account awaiting admin approval' });
        }

        req.user = user;
        next();
    } catch (error) {
        return res.status(401).json({ success: false, message: 'Invalid or expired token' });
    }
};

const authorize = (...roles) => {
    return (req, res, next) => {
        if (!req.user || !roles.includes(req.user.Role)) {
            return res.status(403).json({ success: false, message: 'Access denied' });
        }
        next();
    };
};

module.exports = { protect, authorize, JWT_SECRET };