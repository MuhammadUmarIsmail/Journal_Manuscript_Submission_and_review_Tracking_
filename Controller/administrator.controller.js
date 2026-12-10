const { sql, poolPromise } = require('../db');

const parseId = (value) => {
  const id = Number(value);
  return Number.isInteger(id) && id > 0 ? id : null;
};

// 1. GET /api/administrator/publications
const getAdministratorPublications = async (req, res) => {
  try {
    const administratorId = req.user.UserID;
    const pool = await poolPromise;

    const result = await pool.request()
      .input('AssignedAdministratorID', sql.Int, administratorId)
      .query(`
        SELECT
          p.PublicationID,
          p.Title,
          p.Type,
          p.ISSN_or_Code,
          p.ResearchDomain,
          p.ConferenceDeadline,
          p.AssignedAdministratorID,
          p.AssignedEditorID,
          p.Status,
          p.CreatedAt,
          e.UserID AS EditorUserID,
          e.FullName AS EditorFullName,
          e.Email AS EditorEmail,
          (SELECT COUNT(*) FROM Manuscripts m WHERE m.PublicationID = p.PublicationID) AS ManuscriptCount
        FROM Publications p
        LEFT JOIN Users e ON p.AssignedEditorID = e.UserID
        WHERE p.AssignedAdministratorID = @AssignedAdministratorID
        ORDER BY p.CreatedAt DESC
      `);

    const publications = result.recordset.map((row) => ({
      PublicationID: row.PublicationID,
      Title: row.Title,
      Type: row.Type,
      ISSN_or_Code: row.ISSN_or_Code,
      ResearchDomain: row.ResearchDomain,
      ConferenceDeadline: row.ConferenceDeadline,
      AssignedAdministratorID: row.AssignedAdministratorID,
      AssignedEditorID: row.AssignedEditorID,
      Status: row.Status,
      CreatedAt: row.CreatedAt,
      EditorName: row.EditorFullName || null,
      EditorEmail: row.EditorEmail || null,
      ManuscriptCount: row.ManuscriptCount,
      AssignedEditor: row.EditorUserID
        ? {
            UserID: row.EditorUserID,
            FullName: row.EditorFullName,
            Email: row.EditorEmail,
          }
        : null,
      _count: {
        Manuscripts: row.ManuscriptCount,
      },
    }));

    return res.status(200).json({
      count: publications.length,
      publications,
    });
  } catch (error) {
    console.error('Get Administrator publications error:', error);
    return res.status(500).json({
      message: 'Failed to fetch assigned publications.',
      error: error.message,
    });
  }
};

// 2. GET /api/administrator/publications/:id
const getAdministratorPublicationById = async (req, res) => {
  try {
    const publicationId = parseId(req.params.id);
    if (!publicationId) {
      return res.status(400).json({
        message: 'Invalid publication ID.',
      });
    }

    const pool = await poolPromise;
    const result = await pool.request()
      .input('PublicationID', sql.Int, publicationId)
      .input('AssignedAdministratorID', sql.Int, req.user.UserID)
      .query(`
        SELECT
          p.PublicationID,
          p.Title,
          p.Type,
          p.ISSN_or_Code,
          p.ResearchDomain,
          p.ConferenceDeadline,
          p.AssignedAdministratorID,
          p.AssignedEditorID,
          p.Status,
          p.CreatedAt,
          e.UserID AS EditorUserID,
          e.FullName AS EditorFullName,
          e.Email AS EditorEmail,
          (SELECT COUNT(*) FROM Manuscripts m WHERE m.PublicationID = p.PublicationID) AS ManuscriptCount
        FROM Publications p
        LEFT JOIN Users e ON p.AssignedEditorID = e.UserID
        WHERE p.PublicationID = @PublicationID
          AND p.AssignedAdministratorID = @AssignedAdministratorID
      `);

    const row = result.recordset[0];
    if (!row) {
      return res.status(404).json({
        message: 'Publication not found or not assigned to you.',
      });
    }

    const publication = {
      PublicationID: row.PublicationID,
      Title: row.Title,
      Type: row.Type,
      ISSN_or_Code: row.ISSN_or_Code,
      ResearchDomain: row.ResearchDomain,
      ConferenceDeadline: row.ConferenceDeadline,
      AssignedAdministratorID: row.AssignedAdministratorID,
      AssignedEditorID: row.AssignedEditorID,
      Status: row.Status,
      CreatedAt: row.CreatedAt,
      EditorName: row.EditorFullName || null,
      EditorEmail: row.EditorEmail || null,
      ManuscriptCount: row.ManuscriptCount,
      AssignedEditor: row.EditorUserID
        ? {
            UserID: row.EditorUserID,
            FullName: row.EditorFullName,
            Email: row.EditorEmail,
          }
        : null,
      _count: {
        Manuscripts: row.ManuscriptCount,
      },
    };

    return res.status(200).json({ publication });
  } catch (error) {
    console.error('Get Administrator publication error:', error);
    return res.status(500).json({
      message: 'Failed to fetch publication.',
      error: error.message,
    });
  }
};

// 3. GET /api/administrator/editors
const getApprovedEditors = async (req, res) => {
  try {
    const pool = await poolPromise;
    const result = await pool.request().query(`
      SELECT UserID, FullName, Email, Affiliation, ResearchDomain, Specialization
      FROM Users
      WHERE Role = 'Editor'
        AND IsApproved = 1
        AND (AccountStatus = 'Active' OR AccountStatus IS NULL)
      ORDER BY FullName ASC
    `);

    return res.status(200).json({
      count: result.recordset.length,
      editors: result.recordset,
    });
  } catch (error) {
    console.error('Get approved Editors error:', error);
    return res.status(500).json({
      message: 'Failed to fetch approved Editors.',
      error: error.message,
    });
  }
};

// 4. PATCH /api/administrator/publications/:id/assign-editor
const assignEditorToPublication = async (req, res) => {
  try {
    const publicationId = parseId(req.params.id);
    const editorId = parseId(req.body.EditorID ?? req.body.editorId);

    if (!publicationId) {
      return res.status(400).json({
        message: 'Invalid publication ID.',
      });
    }

    if (!editorId) {
      return res.status(400).json({
        message: 'A valid EditorID is required.',
      });
    }

    const pool = await poolPromise;

    // Verify publication belongs to logged-in Administrator
    const pubRes = await pool.request()
      .input('PublicationID', sql.Int, publicationId)
      .input('AssignedAdministratorID', sql.Int, req.user.UserID)
      .query(`
        SELECT PublicationID, Title, Type, AssignedAdministratorID, AssignedEditorID, Status
        FROM Publications
        WHERE PublicationID = @PublicationID
          AND AssignedAdministratorID = @AssignedAdministratorID
      `);

    const publication = pubRes.recordset[0];
    if (!publication) {
      return res.status(404).json({
        message: 'Publication not found or not assigned to you.',
      });
    }

    // Verify target Editor exists and is approved
    const editorRes = await pool.request()
      .input('UserID', sql.Int, editorId)
      .query(`
        SELECT UserID, FullName, Role, IsApproved, AccountStatus
        FROM Users
        WHERE UserID = @UserID
      `);

    const editor = editorRes.recordset[0];
    if (
      !editor ||
      editor.Role !== 'Editor' ||
      (editor.IsApproved !== true && editor.IsApproved !== 1) ||
      editor.AccountStatus === 'Suspended'
    ) {
      return res.status(400).json({
        message: 'The selected Editor does not exist or is not approved.',
      });
    }

    if (publication.AssignedEditorID === editorId) {
      return res.status(400).json({
        message: 'This Editor is already assigned to the publication.',
      });
    }

    const transaction = new sql.Transaction(pool);
    await transaction.begin();

    try {
      const updateRes = await new sql.Request(transaction)
        .input('PublicationID', sql.Int, publicationId)
        .input('AssignedEditorID', sql.Int, editorId)
        .query(`
          UPDATE Publications
          SET AssignedEditorID = @AssignedEditorID,
              Status = 'Live'
          OUTPUT
            INSERTED.PublicationID,
            INSERTED.Title,
            INSERTED.Type,
            INSERTED.AssignedAdministratorID,
            INSERTED.AssignedEditorID,
            INSERTED.Status
          WHERE PublicationID = @PublicationID
        `);

      const updatedPublication = updateRes.recordset[0];

      await new sql.Request(transaction)
        .input('UserID', sql.Int, editorId)
        .input('Title', sql.NVarChar, 'New Publication Assigned')
        .input(
          'Message',
          sql.NVarChar,
          `You have been assigned as Editor of "${updatedPublication.Title}". The publication is now live and you can manage manuscript submissions.`
        )
        .input('TargetType', sql.NVarChar, 'Publication')
        .input('TargetID', sql.Int, updatedPublication.PublicationID)
        .query(`
          INSERT INTO Notifications (UserID, Title, Message, TargetType, TargetID)
          VALUES (@UserID, @Title, @Message, @TargetType, @TargetID)
        `);

      await transaction.commit();

      return res.status(200).json({
        message: 'Editor assigned successfully. Publication is now Live.',
        publication: updatedPublication,
      });
    } catch (txErr) {
      await transaction.rollback();
      throw txErr;
    }
  } catch (error) {
    console.error('Assign Editor error:', error);
    return res.status(500).json({
      message: 'Failed to assign Editor.',
      error: error.message,
    });
  }
};

// 5. PATCH /api/administrator/publications/:id
const updateAdministratorPublication = async (req, res) => {
  try {
    const publicationId = parseId(req.params.id);
    if (!publicationId) {
      return res.status(400).json({
        message: 'Invalid publication ID.',
      });
    }

    const {
      Title,
      Type,
      ISSN_or_Code,
      ResearchDomain,
      ConferenceDeadline,
    } = req.body;

    const pool = await poolPromise;
    const pubRes = await pool.request()
      .input('PublicationID', sql.Int, publicationId)
      .input('AssignedAdministratorID', sql.Int, req.user.UserID)
      .query(`
        SELECT PublicationID
        FROM Publications
        WHERE PublicationID = @PublicationID
          AND AssignedAdministratorID = @AssignedAdministratorID
      `);

    if (pubRes.recordset.length === 0) {
      return res.status(404).json({
        message: 'Publication not found or not assigned to you.',
      });
    }

    const setClauses = [];
    const request = pool.request().input('PublicationID', sql.Int, publicationId);

    if (Title !== undefined) {
      if (typeof Title !== 'string' || !Title.trim()) {
        return res.status(400).json({
          message: 'A valid publication title is required.',
        });
      }
      setClauses.push('Title = @Title');
      request.input('Title', sql.NVarChar, Title.trim());
    }

    if (Type !== undefined) {
      if (!['Journal', 'Conference'].includes(Type)) {
        return res.status(400).json({
          message: 'Type must be Journal or Conference.',
        });
      }
      setClauses.push('Type = @Type');
      request.input('Type', sql.NVarChar, Type);
    }

    if (ISSN_or_Code !== undefined) {
      setClauses.push('ISSN_or_Code = @ISSN_or_Code');
      request.input('ISSN_or_Code', sql.NVarChar, ISSN_or_Code ? String(ISSN_or_Code).trim() : null);
    }

    if (ResearchDomain !== undefined) {
      if (typeof ResearchDomain !== 'string' || !ResearchDomain.trim()) {
        return res.status(400).json({
          message: 'A valid ResearchDomain is required.',
        });
      }
      setClauses.push('ResearchDomain = @ResearchDomain');
      request.input('ResearchDomain', sql.NVarChar, ResearchDomain.trim());
    }

    if (ConferenceDeadline !== undefined) {
      if (ConferenceDeadline === null || ConferenceDeadline === '') {
        setClauses.push('ConferenceDeadline = @ConferenceDeadline');
        request.input('ConferenceDeadline', sql.DateTime, null);
      } else {
        const deadline = new Date(ConferenceDeadline);
        if (Number.isNaN(deadline.getTime())) {
          return res.status(400).json({
            message: 'Invalid conference deadline.',
          });
        }
        setClauses.push('ConferenceDeadline = @ConferenceDeadline');
        request.input('ConferenceDeadline', sql.DateTime, deadline);
      }
    }

    if (setClauses.length === 0) {
      return res.status(400).json({
        message: 'No publication details were provided to update.',
      });
    }

    const updateRes = await request.query(`
      UPDATE Publications
      SET ${setClauses.join(', ')}
      OUTPUT
        INSERTED.PublicationID,
        INSERTED.Title,
        INSERTED.Type,
        INSERTED.ISSN_or_Code,
        INSERTED.ResearchDomain,
        INSERTED.ConferenceDeadline,
        INSERTED.AssignedAdministratorID,
        INSERTED.AssignedEditorID,
        INSERTED.Status
      WHERE PublicationID = @PublicationID
    `);

    return res.status(200).json({
      message: 'Publication details updated successfully.',
      publication: updateRes.recordset[0],
    });
  } catch (error) {
    console.error('Update Administrator publication error:', error);
    return res.status(500).json({
      message: 'Failed to update publication details.',
      error: error.message,
    });
  }
};

// 6. GET /api/administrator/publications/:id/manuscripts
const getAdministratorPublicationManuscripts = async (req, res) => {
  try {
    const publicationId = parseId(req.params.id);
    if (!publicationId) {
      return res.status(400).json({
        message: 'Invalid publication ID.',
      });
    }

    const pool = await poolPromise;
    const pubRes = await pool.request()
      .input('PublicationID', sql.Int, publicationId)
      .input('AssignedAdministratorID', sql.Int, req.user.UserID)
      .query(`
        SELECT PublicationID, Title
        FROM Publications
        WHERE PublicationID = @PublicationID
          AND AssignedAdministratorID = @AssignedAdministratorID
      `);

    const publication = pubRes.recordset[0];
    if (!publication) {
      return res.status(404).json({
        message: 'Publication not found or not assigned to you.',
      });
    }

    const msRes = await pool.request()
      .input('PublicationID', sql.Int, publicationId)
      .query(`
        SELECT
          m.ManuscriptID,
          m.Title,
          m.CurrentStatus,
          m.SubmittedDate,
          m.CurrentVersion,
          u.UserID AS AuthorUserID,
          u.FullName AS AuthorFullName,
          u.Email AS AuthorEmail
        FROM Manuscripts m
        INNER JOIN Users u ON m.MainAuthorID = u.UserID
        WHERE m.PublicationID = @PublicationID
        ORDER BY m.SubmittedDate DESC
      `);

    const manuscripts = msRes.recordset.map((row) => ({
      ManuscriptID: row.ManuscriptID,
      Title: row.Title,
      CurrentStatus: row.CurrentStatus,
      SubmittedDate: row.SubmittedDate,
      CurrentVersion: row.CurrentVersion,
      AuthorName: row.AuthorFullName,
      AuthorEmail: row.AuthorEmail,
      MainAuthor: {
        UserID: row.AuthorUserID,
        FullName: row.AuthorFullName,
        Email: row.AuthorEmail,
      },
    }));

    return res.status(200).json({
      publication,
      count: manuscripts.length,
      manuscripts,
    });
  } catch (error) {
    console.error('Get Administrator publication manuscripts error:', error);
    return res.status(500).json({
      message: 'Failed to fetch publication manuscripts.',
      error: error.message,
    });
  }
};

module.exports = {
  getAdministratorPublications,
  getAdministratorPublicationById,
  getApprovedEditors,
  assignEditorToPublication,
  updateAdministratorPublication,
  getAdministratorPublicationManuscripts,
};