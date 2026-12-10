const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const { sql, poolPromise } = require('../db');
const authMiddleware = require('../middleware/auth.middleware');

const JWT_SECRET = authMiddleware.JWT_SECRET || process.env.JWT_SECRET;
const ALLOWED_ROLES = ['Author', 'Editor', 'Reviewer', 'Administrator'];

const generateToken = (user) => {
  return jwt.sign(
    {
      UserID: user.UserID,
      userId: user.UserID,
      Role: user.Role,
      role: user.Role,
      Email: user.Email,
    },
    JWT_SECRET,
    {
      expiresIn: process.env.JWT_EXPIRES_IN || '7d',
    }
  );
};

// 1. POST /api/auth/register
const register = async (req, res) => {
  try {
    const FullName = req.body.FullName ?? req.body.fullName;
    const Email = req.body.Email ?? req.body.email;
    const Password = req.body.Password ?? req.body.password;
    const Role = req.body.Role ?? req.body.role;
    const Affiliation = req.body.Affiliation ?? req.body.affiliation;
    const ResearchDomain = req.body.ResearchDomain ?? req.body.researchDomain;
    const Specialization = req.body.Specialization ?? req.body.specialization;

    if (!FullName || !Email || !Password) {
      return res.status(400).json({
        success: false,
        message: 'Full name, email and password are required',
      });
    }

    if (
      typeof FullName !== 'string' ||
      typeof Email !== 'string' ||
      typeof Password !== 'string'
    ) {
      return res.status(400).json({
        success: false,
        message: 'Invalid input data',
      });
    }

    if (FullName.trim().length > 100 || Email.trim().length > 100) {
      return res.status(400).json({
        success: false,
        message: 'Name or email is too long',
      });
    }

    if (Password.length < 8) {
      return res.status(400).json({
        success: false,
        message: 'Password must contain at least 8 characters',
      });
    }

    const selectedRole = Role || 'Author';

    if (!ALLOWED_ROLES.includes(selectedRole)) {
      return res.status(400).json({
        success: false,
        message: 'Invalid registration role',
      });
    }

    if (
      !ResearchDomain ||
      typeof ResearchDomain !== 'string' ||
      !ResearchDomain.trim()
    ) {
      return res.status(400).json({
        success: false,
        message: 'Research domain is required',
      });
    }

    if (
      ['Editor', 'Reviewer', 'Administrator'].includes(selectedRole) &&
      (
        !Specialization ||
        typeof Specialization !== 'string' ||
        !Specialization.trim()
      )
    ) {
      return res.status(400).json({
        success: false,
        message: 'Specialization is required for Editors, Reviewers and Administrators',
      });
    }

    if (Affiliation != null && typeof Affiliation !== 'string') {
      return res.status(400).json({
        success: false,
        message: 'Invalid affiliation',
      });
    }

    const normalizedEmail = Email.trim().toLowerCase();
    const pool = await poolPromise;

    const existing = await pool.request()
      .input('Email', sql.NVarChar, normalizedEmail)
      .query('SELECT UserID FROM Users WHERE LOWER(Email) = @Email');

    if (existing.recordset.length > 0) {
      return res.status(409).json({
        success: false,
        message: 'Email already registered',
      });
    }

    const hashedPassword = await bcrypt.hash(Password, 12);
    const isApproved = selectedRole === 'Author';

    const transaction = new sql.Transaction(pool);
    await transaction.begin();

    try {
      const insertRes = await new sql.Request(transaction)
        .input('FullName', sql.NVarChar, FullName.trim())
        .input('Email', sql.NVarChar, normalizedEmail)
        .input('PasswordHash', sql.NVarChar, hashedPassword)
        .input('Role', sql.NVarChar, selectedRole)
        .input('Affiliation', sql.NVarChar, Affiliation?.trim() || null)
        .input('ResearchDomain', sql.NVarChar, ResearchDomain.trim())
        .input('Specialization', sql.NVarChar, Specialization?.trim() || null)
        .input('IsApproved', sql.Bit, isApproved ? 1 : 0)
        .input('AccountStatus', sql.NVarChar, 'Active')
        .query(`
          INSERT INTO Users (FullName, Email, PasswordHash, Role, Affiliation, ResearchDomain, Specialization, IsApproved, AccountStatus)
          OUTPUT
            INSERTED.UserID,
            INSERTED.FullName,
            INSERTED.Email,
            INSERTED.Role,
            INSERTED.Affiliation,
            INSERTED.ResearchDomain,
            INSERTED.Specialization,
            INSERTED.IsApproved,
            INSERTED.AccountStatus
          VALUES (@FullName, @Email, @PasswordHash, @Role, @Affiliation, @ResearchDomain, @Specialization, @IsApproved, @AccountStatus)
        `);

      const createdUser = insertRes.recordset[0];

      // Notify all approved Admins when a non-Author registers
      if (!isApproved) {
        const adminsRes = await new sql.Request(transaction)
          .query(`SELECT UserID FROM Users WHERE Role = 'Admin' AND IsApproved = 1`);

        for (const admin of adminsRes.recordset) {
          await new sql.Request(transaction)
            .input('UserID', sql.Int, admin.UserID)
            .input('Title', sql.NVarChar, `New ${selectedRole} Registration`)
            .input(
              'Message',
              sql.NVarChar,
              `${createdUser.FullName} has registered as a ${selectedRole} and is waiting for your approval.`
            )
            .query(`
              INSERT INTO Notifications (UserID, Title, Message)
              VALUES (@UserID, @Title, @Message)
            `);
        }
      }

      await transaction.commit();

      return res.status(201).json({
        success: true,
        message: isApproved
          ? 'Registration successful. You can now log in.'
          : 'Registration successful. Await admin approval.',
        user: {
          ...createdUser,
          IsApproved: Boolean(createdUser.IsApproved),
        },
      });
    } catch (txErr) {
      await transaction.rollback();
      throw txErr;
    }
  } catch (error) {
    console.error('Registration error:', error);
    return res.status(500).json({
      success: false,
      message: 'Registration failed',
      error: error.message,
    });
  }
};

// 2. POST /api/auth/login
const login = async (req, res) => {
  try {
    const Email = req.body.Email ?? req.body.email;
    const Password = req.body.Password ?? req.body.password;

    if (!Email || !Password) {
      return res.status(400).json({
        success: false,
        message: 'Email and password are required',
      });
    }

    const pool = await poolPromise;
    const result = await pool.request()
      .input('Email', sql.NVarChar, String(Email).trim().toLowerCase())
      .query('SELECT * FROM Users WHERE LOWER(Email) = @Email');

    const user = result.recordset[0];
    if (!user) {
      return res.status(401).json({
        success: false,
        message: 'Invalid email or password',
      });
    }

    const passwordMatches = await bcrypt.compare(Password, user.PasswordHash);
    if (!passwordMatches) {
      return res.status(401).json({
        success: false,
        message: 'Invalid email or password',
      });
    }

    if (user.IsApproved !== true && user.IsApproved !== 1) {
      return res.status(403).json({
        success: false,
        message: 'Account awaiting admin approval',
      });
    }

    if (user.AccountStatus === 'Suspended') {
      return res.status(403).json({
        success: false,
        message: 'Your account has been suspended by the Admin. Please contact the Admin.',
        code: 'ACCOUNT_SUSPENDED',
      });
    }

    const token = generateToken(user);

    const safeUser = {
      UserID: user.UserID,
      userId: user.UserID,
      FullName: user.FullName,
      fullName: user.FullName,
      Email: user.Email,
      email: user.Email,
      Role: user.Role,
      role: user.Role,
      Affiliation: user.Affiliation,
      ResearchDomain: user.ResearchDomain,
      Specialization: user.Specialization,
      IsApproved: Boolean(user.IsApproved),
      AccountStatus: user.AccountStatus || 'Active',
    };

    return res.status(200).json({
      success: true,
      message: 'Login successful',
      token,
      user: safeUser,
    });
  } catch (error) {
    console.error('Login error:', error);
    return res.status(500).json({
      success: false,
      message: 'Login failed',
      error: error.message,
    });
  }
};

// 3. GET /api/auth/me
const getMe = async (req, res) => {
  return res.status(200).json({
    success: true,
    user: req.user,
  });
};

// 4. PATCH /api/auth/change-password
const changePassword = async (req, res) => {
  try {
    const CurrentPassword = req.body.CurrentPassword ?? req.body.currentPassword;
    const NewPassword = req.body.NewPassword ?? req.body.newPassword;
    const ConfirmPassword = req.body.ConfirmPassword ?? req.body.confirmPassword;

    if (!CurrentPassword || !NewPassword) {
      return res.status(400).json({
        success: false,
        message: 'Both passwords are required',
      });
    }

    if (typeof NewPassword !== 'string' || NewPassword.length < 8) {
      return res.status(400).json({
        success: false,
        message: 'New password must contain at least 8 characters',
      });
    }

    if (ConfirmPassword !== undefined && NewPassword !== ConfirmPassword) {
      return res.status(400).json({
        success: false,
        message: 'New password and confirmation do not match',
      });
    }

    const pool = await poolPromise;
    const result = await pool.request()
      .input('UserID', sql.Int, req.user.UserID)
      .query('SELECT PasswordHash FROM Users WHERE UserID = @UserID');

    const user = result.recordset[0];
    if (!user) {
      return res.status(404).json({
        success: false,
        message: 'User not found',
      });
    }

    const matches = await bcrypt.compare(CurrentPassword, user.PasswordHash);
    if (!matches) {
      return res.status(400).json({
        success: false,
        message: 'Current password is incorrect',
      });
    }

    const hashedPassword = await bcrypt.hash(NewPassword, 12);
    await pool.request()
      .input('UserID', sql.Int, req.user.UserID)
      .input('PasswordHash', sql.NVarChar, hashedPassword)
      .query('UPDATE Users SET PasswordHash = @PasswordHash WHERE UserID = @UserID');

    return res.status(200).json({
      success: true,
      message: 'Password changed successfully',
    });
  } catch (error) {
    console.error('Change password error:', error);
    return res.status(500).json({
      success: false,
      message: 'Could not change password',
      error: error.message,
    });
  }
};

module.exports = {
  register,
  login,
  getMe,
  changePassword,
};