const { sql, poolPromise } = require('../db');

// 1. GET /api/admin/dashboard
const getDashboard = async (req, res) => {
  try {
    const pool = await poolPromise;
    const result = await pool.request().query(`
      SELECT
        COUNT(*) AS totalUsers,
        ISNULL(SUM(CASE WHEN Role = 'Author' THEN 1 ELSE 0 END), 0) AS totalAuthors,
        ISNULL(SUM(CASE WHEN Role = 'Editor' THEN 1 ELSE 0 END), 0) AS totalEditors,
        ISNULL(SUM(CASE WHEN Role = 'Reviewer' THEN 1 ELSE 0 END), 0) AS totalReviewers,
        ISNULL(SUM(CASE WHEN Role = 'Administrator' THEN 1 ELSE 0 END), 0) AS totalAdministrators,
        ISNULL(SUM(CASE WHEN Role IN ('Editor', 'Reviewer', 'Administrator') AND (IsApproved = 0 OR IsApproved IS NULL) THEN 1 ELSE 0 END), 0) AS pendingApprovals,
        (SELECT COUNT(*) FROM Publications) AS totalPublications,
        (SELECT COUNT(*) FROM Manuscripts) AS totalManuscripts
      FROM Users
    `);

    const stats = result.recordset[0];
    return res.status(200).json({
      success: true,
      dashboard: {
        totalUsers: stats.totalUsers,
        totalAuthors: stats.totalAuthors,
        totalEditors: stats.totalEditors,
        totalReviewers: stats.totalReviewers,
        pendingApprovals: stats.pendingApprovals,
        totalPublications: stats.totalPublications,
        totalManuscripts: stats.totalManuscripts,
        totalAdministrators: stats.totalAdministrators,
      },
    });
  } catch (error) {
    console.error('Dashboard error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to load admin dashboard',
      error: error.message,
    });
  }
};

// 2. GET /api/admin/users
const getAllUsers = async (req, res) => {
  try {
    const pool = await poolPromise;
    const result = await pool.request().query(`
      SELECT UserID, FullName, Email, Role, Affiliation, ResearchDomain, Specialization, IsApproved, AccountStatus, CreatedAt
      FROM Users
      WHERE Role <> 'Admin'
      ORDER BY CreatedAt DESC
    `);

    return res.status(200).json({
      success: true,
      count: result.recordset.length,
      users: result.recordset,
    });
  } catch (error) {
    console.error('Get users error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch users',
      error: error.message,
    });
  }
};

// 3. GET /api/admin/users/pending
const getPendingUsers = async (req, res) => {
  try {
    const pool = await poolPromise;
    const result = await pool.request().query(`
      SELECT UserID, FullName, Email, Role, Affiliation, ResearchDomain, Specialization, IsApproved, AccountStatus, CreatedAt
      FROM Users
      WHERE Role IN ('Editor', 'Reviewer', 'Administrator')
        AND (IsApproved = 0 OR IsApproved IS NULL)
      ORDER BY CreatedAt ASC
    `);

    return res.status(200).json({
      success: true,
      count: result.recordset.length,
      users: result.recordset,
    });
  } catch (error) {
    console.error('Pending users error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch pending users',
      error: error.message,
    });
  }
};

// 4. PATCH /api/admin/users/:id/approve (also supports legacy PUT /users/:id/status)
const approveUser = async (req, res) => {
  try {
    const userId = parseInt(req.params.id, 10);
    if (!Number.isInteger(userId) || userId <= 0) {
      return res.status(400).json({
        success: false,
        message: 'Invalid user ID',
      });
    }

    const pool = await poolPromise;
    const userRes = await pool.request()
      .input('UserID', sql.Int, userId)
      .query(`
        SELECT UserID, FullName, Email, Role, IsApproved, AccountStatus
        FROM Users
        WHERE UserID = @UserID
      `);

    const user = userRes.recordset[0];
    if (!user) {
      return res.status(404).json({
        success: false,
        message: 'User not found',
      });
    }

    // Legacy support if an older Flutter screen explicitly sends unapprove/suspend payload
    const rawApproved = req.body?.IsApproved ?? req.body?.isApproved;
    const statusStr = (req.body?.status || req.body?.accountStatus || '').toString().toLowerCase();
    const isExplicitRevoke =
      rawApproved === false || rawApproved === 0 || statusStr === 'suspended' || statusStr === 'unapproved';

    if (isExplicitRevoke) {
      await pool.request()
        .input('UserID', sql.Int, userId)
        .query(`UPDATE Users SET IsApproved = 0, AccountStatus = 'Suspended' WHERE UserID = @UserID`);

      return res.status(200).json({
        success: true,
        message: 'User account set to unapproved/suspended.',
      });
    }

    if (!['Editor', 'Reviewer', 'Administrator'].includes(user.Role)) {
      return res.status(400).json({
        success: false,
        message: 'This account does not require Admin approval.',
      });
    }

    if (user.IsApproved === true || user.IsApproved === 1) {
      return res.status(400).json({
        success: false,
        message: 'User is already approved',
      });
    }

    const transaction = new sql.Transaction(pool);
    await transaction.begin();

    try {
      const updateRes = await new sql.Request(transaction)
        .input('UserID', sql.Int, userId)
        .query(`
          UPDATE Users
          SET IsApproved = 1, AccountStatus = 'Active'
          OUTPUT INSERTED.UserID, INSERTED.FullName, INSERTED.Email, INSERTED.Role, INSERTED.IsApproved, INSERTED.AccountStatus
          WHERE UserID = @UserID
        `);

      await new sql.Request(transaction)
        .input('UserID', sql.Int, userId)
        .input('Title', sql.NVarChar, 'Account Approved')
        .input(
          'Message',
          sql.NVarChar,
          `Your ${user.Role} account has been approved by the Admin. You can now log in to ScholarTrack.`
        )
        .input('TargetType', sql.NVarChar, 'Profile')
        .query(`
          INSERT INTO Notifications (UserID, Title, Message, TargetType)
          VALUES (@UserID, @Title, @Message, @TargetType)
        `);

      await transaction.commit();

      return res.status(200).json({
        success: true,
        message: 'User approved successfully',
        user: updateRes.recordset[0],
      });
    } catch (txErr) {
      await transaction.rollback();
      throw txErr;
    }
  } catch (error) {
    console.error('Approve user error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to approve user',
      error: error.message,
    });
  }
};

// 5. PATCH /api/admin/users/:id/reject
const rejectUser = async (req, res) => {
  return res.status(409).json({
    success: false,
    message: 'Rejection cannot be permanently recorded with the current schema. No user was deleted.',
  });
};

// 6. GET /api/admin/users/:id
const getUserById = async (req, res) => {
  try {
    const userId = parseInt(req.params.id, 10);
    if (!Number.isInteger(userId) || userId <= 0) {
      return res.status(400).json({
        success: false,
        message: 'Invalid user ID',
      });
    }

    const pool = await poolPromise;
    const result = await pool.request()
      .input('UserID', sql.Int, userId)
      .query(`
        SELECT UserID, FullName, Email, Role, Affiliation, ResearchDomain, Specialization, IsApproved, AccountStatus, CreatedAt
        FROM Users
        WHERE UserID = @UserID
      `);

    const user = result.recordset[0];
    if (!user) {
      return res.status(404).json({
        success: false,
        message: 'User not found',
      });
    }

    return res.status(200).json({
      success: true,
      user,
    });
  } catch (error) {
    console.error('Get user error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch user',
      error: error.message,
    });
  }
};

// 7. PATCH /api/admin/users/:id/toggle-suspension
const toggleUserSuspension = async (req, res) => {
  try {
    const userId = parseInt(req.params.id, 10);
    if (!Number.isInteger(userId) || userId <= 0) {
      return res.status(400).json({
        success: false,
        message: 'Invalid user ID.',
      });
    }

    const pool = await poolPromise;
    const userRes = await pool.request()
      .input('UserID', sql.Int, userId)
      .query(`
        SELECT UserID, FullName, Email, Role, IsApproved, AccountStatus
        FROM Users
        WHERE UserID = @UserID
      `);

    const user = userRes.recordset[0];
    if (!user) {
      return res.status(404).json({
        success: false,
        message: 'User not found.',
      });
    }

    if (user.UserID === req.user.UserID) {
      return res.status(400).json({
        success: false,
        message: 'You cannot suspend your own account.',
      });
    }

    if (user.Role === 'Admin') {
      return res.status(403).json({
        success: false,
        message: 'Admin accounts cannot be suspended here.',
      });
    }

    if (!user.IsApproved) {
      return res.status(400).json({
        success: false,
        message: 'Approve this user before changing their access status.',
      });
    }

    const newStatus = user.AccountStatus === 'Suspended' ? 'Active' : 'Suspended';

    const transaction = new sql.Transaction(pool);
    await transaction.begin();

    try {
      const updateRes = await new sql.Request(transaction)
        .input('UserID', sql.Int, userId)
        .input('AccountStatus', sql.NVarChar, newStatus)
        .query(`
          UPDATE Users
          SET AccountStatus = @AccountStatus
          OUTPUT INSERTED.UserID, INSERTED.FullName, INSERTED.Email, INSERTED.Role, INSERTED.IsApproved, INSERTED.AccountStatus
          WHERE UserID = @UserID
        `);

      await new sql.Request(transaction)
        .input('UserID', sql.Int, userId)
        .input(
          'Title',
          sql.NVarChar,
          newStatus === 'Suspended' ? 'Account Suspended' : 'Account Reactivated'
        )
        .input(
          'Message',
          sql.NVarChar,
          newStatus === 'Suspended'
            ? 'Your ScholarTrack account has been suspended by the Admin. You cannot access the system until your account is reactivated.'
            : 'Your ScholarTrack account has been reactivated by the Admin. You can now access ScholarTrack again.'
        )
        .input('TargetType', sql.NVarChar, 'Profile')
        .query(`
          INSERT INTO Notifications (UserID, Title, Message, TargetType)
          VALUES (@UserID, @Title, @Message, @TargetType)
        `);

      await transaction.commit();

      return res.status(200).json({
        success: true,
        message:
          newStatus === 'Suspended'
            ? 'User access suspended successfully.'
            : 'User access restored successfully.',
        user: updateRes.recordset[0],
      });
    } catch (txErr) {
      await transaction.rollback();
      throw txErr;
    }
  } catch (error) {
    console.error('Toggle user suspension error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to update user access status.',
      error: error.message,
    });
  }
};

// 8. GET /api/admin/administrators
const getAdministrators = async (req, res) => {
  try {
    const pool = await poolPromise;
    const result = await pool.request().query(`
      SELECT UserID, FullName, Email, Affiliation, ResearchDomain, Specialization, AccountStatus
      FROM Users
      WHERE Role = 'Administrator' AND IsApproved = 1
      ORDER BY FullName ASC
    `);

    return res.status(200).json({
      success: true,
      count: result.recordset.length,
      administrators: result.recordset,
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch administrators.',
      error: error.message,
    });
  }
};

// 9. GET /api/admin/publications
const getPublications = async (req, res) => {
  try {
    const pool = await poolPromise;
    const result = await pool.request().query(`
      SELECT p.*,
             u.FullName AS AdministratorName,
             u.Email AS AdministratorEmail,
             e.FullName AS EditorName,
             (SELECT COUNT(*) FROM Manuscripts m WHERE m.PublicationID = p.PublicationID) AS ManuscriptCount
      FROM Publications p
      LEFT JOIN Users u ON p.AssignedAdministratorID = u.UserID
      LEFT JOIN Users e ON p.AssignedEditorID = e.UserID
      ORDER BY p.PublicationID DESC
    `);

    return res.status(200).json({
      success: true,
      count: result.recordset.length,
      publications: result.recordset,
    });
  } catch (error) {
    return res.status(500).json({
      success: false,
      message: 'Failed to fetch publications.',
      error: error.message,
    });
  }
};

// 10. POST /api/admin/publications
const createPublication = async (req, res) => {
  try {
    const { Title, Type, ISSN_or_Code, ResearchDomain, ConferenceDeadline, Status } = req.body;
    const rawAdminId = req.body.AssignedAdministratorID ?? req.body.AdministratorID;
    const adminId = parseInt(rawAdminId, 10);

    if (!Title || !['Journal', 'Conference'].includes(Type) || !ResearchDomain || isNaN(adminId)) {
      return res.status(400).json({
        success: false,
        message: 'Title, valid Type (Journal/Conference), ResearchDomain, and AssignedAdministratorID are required.',
      });
    }

    const pool = await poolPromise;
    const adminCheck = await pool.request()
      .input('UserID', sql.Int, adminId)
      .query(`
        SELECT UserID, FullName
        FROM Users
        WHERE UserID = @UserID AND Role = 'Administrator' AND IsApproved = 1
      `);

    if (adminCheck.recordset.length === 0) {
      return res.status(400).json({
        success: false,
        message: 'Selected Administrator is invalid or not approved.',
      });
    }

    const deadline = Type === 'Conference' && ConferenceDeadline ? new Date(ConferenceDeadline) : null;
    const pubStatus = ['Draft', 'Live'].includes(Status) ? Status : 'Live';

    const insertRes = await pool.request()
      .input('Title', sql.NVarChar, Title.trim())
      .input('Type', sql.NVarChar, Type)
      .input('ISSN_or_Code', sql.NVarChar, ISSN_or_Code || null)
      .input('ResearchDomain', sql.NVarChar, ResearchDomain.trim())
      .input('ConferenceDeadline', sql.DateTime, deadline)
      .input('Status', sql.NVarChar, pubStatus)
      .input('AssignedAdministratorID', sql.Int, adminId)
      .query(`
        INSERT INTO Publications (Title, Type, ISSN_or_Code, ResearchDomain, ConferenceDeadline, Status, AssignedAdministratorID)
        OUTPUT INSERTED.*
        VALUES (@Title, @Type, @ISSN_or_Code, @ResearchDomain, @ConferenceDeadline, @Status, @AssignedAdministratorID)
      `);

    const createdPub = insertRes.recordset[0];

    await pool.request()
      .input('UserID', sql.Int, adminId)
      .input('Title', sql.NVarChar, `New ${Type} Assigned`)
      .input(
        'Message',
        sql.NVarChar,
        `You have been assigned as Administrator for "${Title.trim()}". Please appoint an Editor and manage the venue.`
      )
      .input('TargetType', sql.NVarChar, 'Publication')
      .input('TargetID', sql.Int, createdPub.PublicationID)
      .query(`
        INSERT INTO Notifications (UserID, Title, Message, TargetType, TargetID)
        VALUES (@UserID, @Title, @Message, @TargetType, @TargetID)
      `);

    return res.status(201).json({
      success: true,
      message: `${Type} created and assigned to Administrator successfully.`,
      publication: createdPub,
    });
  } catch (error) {
    console.error('Create publication error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to create publication.',
      error: error.message,
    });
  }
};

// 11. PATCH /api/admin/publications/:id/assign-administrator
const assignAdministratorToPublication = async (req, res) => {
  try {
    const publicationId = parseInt(req.params.id, 10);
    const rawAdminId = req.body.AssignedAdministratorID ?? req.body.AdministratorID;
    const adminId = parseInt(rawAdminId, 10);

    if (isNaN(publicationId) || isNaN(adminId)) {
      return res.status(400).json({
        success: false,
        message: 'Valid PublicationID and AssignedAdministratorID are required.',
      });
    }

    const pool = await poolPromise;
    const adminCheck = await pool.request()
      .input('UserID', sql.Int, adminId)
      .query(`
        SELECT UserID, FullName
        FROM Users
        WHERE UserID = @UserID AND Role = 'Administrator' AND IsApproved = 1
      `);

    if (adminCheck.recordset.length === 0) {
      return res.status(400).json({
        success: false,
        message: 'Selected Administrator is invalid or not approved.',
      });
    }

    const updateRes = await pool.request()
      .input('PublicationID', sql.Int, publicationId)
      .input('AssignedAdministratorID', sql.Int, adminId)
      .query(`
        UPDATE Publications
        SET AssignedAdministratorID = @AssignedAdministratorID
        OUTPUT INSERTED.*
        WHERE PublicationID = @PublicationID
      `);

    if (updateRes.recordset.length === 0) {
      return res.status(404).json({
        success: false,
        message: 'Publication not found.',
      });
    }

    const pub = updateRes.recordset[0];
    await pool.request()
      .input('UserID', sql.Int, adminId)
      .input('Title', sql.NVarChar, `${pub.Type} Assigned to You`)
      .input('Message', sql.NVarChar, `You have been assigned as Administrator for "${pub.Title}".`)
      .input('TargetType', sql.NVarChar, 'Publication')
      .input('TargetID', sql.Int, pub.PublicationID)
      .query(`
        INSERT INTO Notifications (UserID, Title, Message, TargetType, TargetID)
        VALUES (@UserID, @Title, @Message, @TargetType, @TargetID)
      `);

    return res.status(200).json({
      success: true,
      message: `Publication assigned to ${adminCheck.recordset[0].FullName} successfully.`,
      publication: pub,
    });
  } catch (error) {
    console.error('Assign administrator error:', error);
    return res.status(500).json({
      success: false,
      message: 'Failed to assign administrator.',
      error: error.message,
    });
  }
};

module.exports = {
  getDashboard,
  getAllUsers,
  getPendingUsers,
  approveUser,
  rejectUser,
  getUserById,
  toggleUserSuspension,
  getAdministrators,
  getPublications,
  createPublication,
  assignAdministratorToPublication,
};