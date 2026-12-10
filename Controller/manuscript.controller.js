const path = require('path');
const fs = require('fs/promises');
const { sql, poolPromise } = require('../db');

const parseId = (value) => {
  const id = Number(value);
  return Number.isInteger(id) && id > 0 ? id : null;
};

const toRelativeUploadPath = (filePath) =>
  path.relative(process.cwd(), filePath).split(path.sep).join('/');

async function safeUnlink(filePath) {
  if (!filePath) return;
  try {
    await fs.unlink(filePath);
  } catch (_) {}
}

// 1. POST /api/manuscripts
const submitManuscript = async (req, res) => {
  const uploadedFile =
    req.file || req.files?.ManuscriptFile?.[0] || req.files?.file?.[0] || null;
  const uploadedFilePath = uploadedFile?.path || null;

  let transaction;

  try {
    const authorId = req.user.UserID;
    const { PublicationID, Title, Abstract, Keywords, CoAuthors } = req.body;

    const publicationId = parseId(PublicationID);
    if (!publicationId) {
      await safeUnlink(uploadedFilePath);
      return res.status(400).json({
        message: 'A valid PublicationID is required.',
      });
    }

    if (
      typeof Title !== 'string' ||
      !Title.trim() ||
      typeof Abstract !== 'string' ||
      !Abstract.trim()
    ) {
      await safeUnlink(uploadedFilePath);
      return res.status(400).json({
        message: 'Title and Abstract are required.',
      });
    }

    if (!uploadedFile) {
      return res.status(400).json({
        message: 'Manuscript file is required.',
      });
    }

    // Parse & validate CoAuthors if provided
    let coAuthors = [];
    if (CoAuthors !== undefined && CoAuthors !== null && CoAuthors !== '') {
      try {
        coAuthors = typeof CoAuthors === 'string' ? JSON.parse(CoAuthors) : CoAuthors;
      } catch {
        await safeUnlink(uploadedFilePath);
        return res.status(400).json({
          message: 'CoAuthors must contain valid JSON.',
        });
      }
    }

    if (!Array.isArray(coAuthors)) {
      await safeUnlink(uploadedFilePath);
      return res.status(400).json({
        message: 'CoAuthors must be an array.',
      });
    }

    for (const author of coAuthors) {
      if (
        !author ||
        !author.FullName ||
        typeof author.FullName !== 'string' ||
        !author.FullName.trim() ||
        !author.Email ||
        typeof author.Email !== 'string' ||
        !author.Email.trim()
      ) {
        await safeUnlink(uploadedFilePath);
        return res.status(400).json({
          message: 'Every co-author must have a name and email.',
        });
      }
    }

    const pool = await poolPromise;

    // Verify publication exists, is Live, and has an AssignedEditorID
    const pubRes = await pool.request()
      .input('PublicationID', sql.Int, publicationId)
      .query(`
        SELECT PublicationID, Title, Type, Status, AssignedEditorID
        FROM Publications
        WHERE PublicationID = @PublicationID
      `);

    const publication = pubRes.recordset[0];
    if (!publication) {
      await safeUnlink(uploadedFilePath);
      return res.status(404).json({
        message: 'Publication not found.',
      });
    }

    if (publication.Status !== 'Live' || !publication.AssignedEditorID) {
      await safeUnlink(uploadedFilePath);
      return res.status(400).json({
        message: 'This publication is not currently accepting submissions.',
      });
    }

    // Prevent duplicate initial submission by the same author to the same publication
    const existingRes = await pool.request()
      .input('PublicationID', sql.Int, publicationId)
      .input('MainAuthorID', sql.Int, authorId)
      .query(`
        SELECT ManuscriptID
        FROM Manuscripts
        WHERE PublicationID = @PublicationID
          AND MainAuthorID = @MainAuthorID
      `);

    if (existingRes.recordset.length > 0) {
      await safeUnlink(uploadedFilePath);
      return res.status(409).json({
        message:
          'You have already submitted a manuscript to this publication. You can submit a new version only if a revision is requested.',
      });
    }

    const relativeFilePath = toRelativeUploadPath(uploadedFilePath);

    transaction = new sql.Transaction(pool);
    await transaction.begin();

    const msInsertRes = await new sql.Request(transaction)
      .input('PublicationID', sql.Int, publicationId)
      .input('MainAuthorID', sql.Int, authorId)
      .input('Title', sql.NVarChar, Title.trim())
      .input('Abstract', sql.NVarChar, Abstract.trim())
      .input('Keywords', sql.NVarChar, Keywords ? String(Keywords).trim() : null)
      .query(`
        INSERT INTO Manuscripts (PublicationID, MainAuthorID, Title, Abstract, Keywords, CurrentVersion, CurrentStatus)
        OUTPUT INSERTED.*
        VALUES (@PublicationID, @MainAuthorID, @Title, @Abstract, @Keywords, 1, 'Submitted')
      `);

    const createdManuscript = msInsertRes.recordset[0];

    const createdCoAuthors = [];
    for (let i = 0; i < coAuthors.length; i++) {
      const ca = coAuthors[i];
      const caInsert = await new sql.Request(transaction)
        .input('ManuscriptID', sql.Int, createdManuscript.ManuscriptID)
        .input('FullName', sql.NVarChar, ca.FullName.trim())
        .input('Email', sql.NVarChar, ca.Email.trim())
        .input('Affiliation', sql.NVarChar, ca.Affiliation ? String(ca.Affiliation).trim() : null)
        .input('AuthorOrder', sql.Int, ca.AuthorOrder || i + 2)
        .query(`
          INSERT INTO ManuscriptCoAuthors (ManuscriptID, FullName, Email, Affiliation, AuthorOrder)
          OUTPUT INSERTED.*
          VALUES (@ManuscriptID, @FullName, @Email, @Affiliation, @AuthorOrder)
        `);
      createdCoAuthors.push(caInsert.recordset[0]);
    }

    const verInsertRes = await new sql.Request(transaction)
      .input('ManuscriptID', sql.Int, createdManuscript.ManuscriptID)
      .input('VersionNumber', sql.Int, 1)
      .input('FilePath', sql.NVarChar, relativeFilePath)
      .input('OriginalFilePath', sql.NVarChar, relativeFilePath)
      .query(`
        INSERT INTO ManuscriptVersions (ManuscriptID, VersionNumber, FilePath, OriginalFilePath)
        OUTPUT INSERTED.*
        VALUES (@ManuscriptID, @VersionNumber, @FilePath, @OriginalFilePath)
      `);

    await new sql.Request(transaction)
      .input('ManuscriptID', sql.Int, createdManuscript.ManuscriptID)
      .input('Status', sql.NVarChar, 'Submitted')
      .input('Remarks', sql.NVarChar, 'Initial manuscript submitted by author.')
      .input('UpdatedBy', sql.Int, authorId)
      .query(`
        INSERT INTO ManuscriptHistory (ManuscriptID, Status, Remarks, UpdatedBy)
        VALUES (@ManuscriptID, @Status, @Remarks, @UpdatedBy)
      `);

    await new sql.Request(transaction)
      .input('UserID', sql.Int, publication.AssignedEditorID)
      .input('Title', sql.NVarChar, 'New Manuscript Submitted')
      .input(
        'Message',
        sql.NVarChar,
        `A new manuscript "${createdManuscript.Title}" has been submitted to "${publication.Title}".`
      )
      .input('RelatedManuscriptID', sql.Int, createdManuscript.ManuscriptID)
      .input('TargetType', sql.NVarChar, 'Manuscript')
      .input('TargetID', sql.Int, createdManuscript.ManuscriptID)
      .query(`
        INSERT INTO Notifications (UserID, Title, Message, RelatedManuscriptID, TargetType, TargetID)
        VALUES (@UserID, @Title, @Message, @RelatedManuscriptID, @TargetType, @TargetID)
      `);

    await transaction.commit();

    return res.status(201).json({
      message: 'Manuscript submitted successfully.',
      manuscript: {
        ...createdManuscript,
        ManuscriptCoAuthors: createdCoAuthors,
        ManuscriptVersions: verInsertRes.recordset,
        Publication: {
          PublicationID: publication.PublicationID,
          Title: publication.Title,
          Type: publication.Type,
          AssignedEditorID: publication.AssignedEditorID,
        },
      },
    });
  } catch (error) {
    if (transaction) {
      try {
        await transaction.rollback();
      } catch (_) {}
    }
    await safeUnlink(uploadedFilePath);
    console.error('Submit manuscript error:', error);
    return res.status(500).json({
      message: 'Failed to submit manuscript.',
      error: error.message,
    });
  }
};

// 2. GET /api/manuscripts/my
const getMyManuscripts = async (req, res) => {
  try {
    const authorId = req.user.UserID;
    const pool = await poolPromise;

    const [msRes, coRes, verRes] = await Promise.all([
      pool.request()
        .input('MainAuthorID', sql.Int, authorId)
        .query(`
          SELECT
            m.*,
            p.Title AS PubTitle,
            p.Type AS PubType
          FROM Manuscripts m
          INNER JOIN Publications p ON m.PublicationID = p.PublicationID
          WHERE m.MainAuthorID = @MainAuthorID
          ORDER BY m.SubmittedDate DESC
        `),
      pool.request()
        .input('MainAuthorID', sql.Int, authorId)
        .query(`
          SELECT ca.*
          FROM ManuscriptCoAuthors ca
          INNER JOIN Manuscripts m ON ca.ManuscriptID = m.ManuscriptID
          WHERE m.MainAuthorID = @MainAuthorID
          ORDER BY ca.AuthorOrder ASC
        `),
      pool.request()
        .input('MainAuthorID', sql.Int, authorId)
        .query(`
          SELECT mv.VersionID, mv.ManuscriptID, mv.VersionNumber, mv.AuthorResponseNote, mv.UploadedAt
          FROM ManuscriptVersions mv
          INNER JOIN Manuscripts m ON mv.ManuscriptID = m.ManuscriptID
          WHERE m.MainAuthorID = @MainAuthorID
          ORDER BY mv.VersionNumber DESC
        `),
    ]);

    const manuscripts = msRes.recordset.map((row) => ({
      ManuscriptID: row.ManuscriptID,
      PublicationID: row.PublicationID,
      MainAuthorID: row.MainAuthorID,
      Title: row.Title,
      Abstract: row.Abstract,
      Keywords: row.Keywords,
      CurrentVersion: row.CurrentVersion,
      CurrentStatus: row.CurrentStatus,
      SubmittedDate: row.SubmittedDate,
      PublicationTitle: row.PubTitle,
      PublicationType: row.PubType,
      Publication: {
        PublicationID: row.PublicationID,
        Title: row.PubTitle,
        Type: row.PubType,
      },
      ManuscriptCoAuthors: coRes.recordset.filter((c) => c.ManuscriptID === row.ManuscriptID),
      ManuscriptVersions: verRes.recordset.filter((v) => v.ManuscriptID === row.ManuscriptID),
    }));

    return res.status(200).json({
      count: manuscripts.length,
      manuscripts,
    });
  } catch (error) {
    console.error('Get my manuscripts error:', error);
    return res.status(500).json({
      message: 'Failed to fetch your manuscripts.',
      error: error.message,
    });
  }
};

// 3. GET /api/manuscripts/:id
const getMyManuscriptById = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    if (!manuscriptId) {
      return res.status(400).json({
        message: 'Invalid manuscript ID.',
      });
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('MainAuthorID', sql.Int, req.user.UserID)
      .query(`
        SELECT
          m.*,
          p.Title AS PubTitle,
          p.Type AS PubType,
          p.ResearchDomain AS PubResearchDomain,
          p.ConferenceDeadline AS PubConferenceDeadline
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE m.ManuscriptID = @ManuscriptID
          AND m.MainAuthorID = @MainAuthorID
      `);

    const row = msRes.recordset[0];
    if (!row) {
      return res.status(404).json({
        message: 'Manuscript not found.',
      });
    }

    const [coRes, verRes, histRes, assignRes] = await Promise.all([
      pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query('SELECT * FROM ManuscriptCoAuthors WHERE ManuscriptID = @ManuscriptID ORDER BY AuthorOrder ASC'),
      pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query(`
          SELECT VersionID, ManuscriptID, VersionNumber, AuthorResponseNote, UploadedAt
          FROM ManuscriptVersions
          WHERE ManuscriptID = @ManuscriptID
          ORDER BY VersionNumber ASC
        `),
      pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query(`
          SELECT *
          FROM ManuscriptHistory
          WHERE ManuscriptID = @ManuscriptID
          ORDER BY Timestamp ASC
        `),
      pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query(`
          SELECT
            ra.AssignmentID,
            ra.VersionNumber,
            ra.AssignmentStatus,
            ra.AssignedDate,
            ra.DueDate,
            r.ReviewID,
            r.Score,
            r.CommentsForAuthor,
            r.Recommendation,
            r.SubmittedDate
          FROM ReviewAssignments ra
          LEFT JOIN Reviews r ON ra.AssignmentID = r.AssignmentID
          WHERE ra.ManuscriptID = @ManuscriptID
          ORDER BY ra.AssignedDate ASC
        `),
    ]);

    const flatAuthorReviews = [];
    const formattedAssignments = assignRes.recordset.map((a) => {
      const reviews = a.ReviewID
        ? [
            {
              ReviewID: a.ReviewID,
              Score: a.Score,
              CommentsForAuthor: a.CommentsForAuthor,
              Recommendation: a.Recommendation,
              SubmittedDate: a.SubmittedDate,
            },
          ]
        : [];

      if (a.ReviewID) {
        flatAuthorReviews.push({
          VersionNumber: a.VersionNumber,
          ReviewID: a.ReviewID,
          Score: a.Score,
          CommentsForAuthor: a.CommentsForAuthor,
          Recommendation: a.Recommendation,
          SubmittedDate: a.SubmittedDate,
        });
      }

      return {
        AssignmentID: a.AssignmentID,
        VersionNumber: a.VersionNumber,
        AssignmentStatus: a.AssignmentStatus,
        AssignedDate: a.AssignedDate,
        DueDate: a.DueDate,
        Reviews: reviews,
      };
    });

    return res.status(200).json({
      manuscript: {
        ManuscriptID: row.ManuscriptID,
        PublicationID: row.PublicationID,
        MainAuthorID: row.MainAuthorID,
        Title: row.Title,
        Abstract: row.Abstract,
        Keywords: row.Keywords,
        CurrentVersion: row.CurrentVersion,
        CurrentStatus: row.CurrentStatus,
        SubmittedDate: row.SubmittedDate,
        PublicationTitle: row.PubTitle,
        PublicationType: row.PubType,
        ResearchDomain: row.PubResearchDomain,
        Publication: {
          PublicationID: row.PublicationID,
          Title: row.PubTitle,
          Type: row.PubType,
          ResearchDomain: row.PubResearchDomain,
          ConferenceDeadline: row.PubConferenceDeadline,
        },
        ManuscriptCoAuthors: coRes.recordset,
        ManuscriptVersions: verRes.recordset,
        ManuscriptHistory: histRes.recordset,
        ReviewAssignments: formattedAssignments,
        Reviews: flatAuthorReviews,
      },
    });
  } catch (error) {
    console.error('Get manuscript details error:', error);
    return res.status(500).json({
      message: 'Failed to fetch manuscript details.',
      error: error.message,
    });
  }
};

// 4. POST /api/manuscripts/:id/revisions
const submitRevision = async (req, res) => {
  const revisedFile =
    req.files?.RevisedManuscript?.[0] || req.files?.file?.[0] || null;
  const responseFile =
    req.files?.ResponseToReviewers?.[0] ||
    req.files?.highlightedFile?.[0] ||
    req.files?.responseFile?.[0] ||
    null;

  const cleanupUploadedFiles = async () => {
    await safeUnlink(revisedFile?.path);
    await safeUnlink(responseFile?.path);
  };

  let transaction;

  try {
    const manuscriptId = parseId(req.params.id);
    const authorId = req.user.UserID;
    const { AuthorResponseNote } = req.body;

    if (!manuscriptId) {
      await cleanupUploadedFiles();
      return res.status(400).json({
        message: 'Invalid manuscript ID.',
      });
    }

    if (!revisedFile || !responseFile) {
      await cleanupUploadedFiles();
      return res.status(400).json({
        message: 'Both the revised manuscript and response-to-reviewers document are required.',
      });
    }

    if (AuthorResponseNote !== undefined && AuthorResponseNote !== null && typeof AuthorResponseNote !== 'string') {
      await cleanupUploadedFiles();
      return res.status(400).json({
        message: 'Author response note must be a string.',
      });
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('MainAuthorID', sql.Int, authorId)
      .query(`
        SELECT
          m.*,
          p.Title AS PubTitle,
          p.AssignedEditorID
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE m.ManuscriptID = @ManuscriptID
          AND m.MainAuthorID = @MainAuthorID
      `);

    const manuscript = msRes.recordset[0];
    if (!manuscript) {
      await cleanupUploadedFiles();
      return res.status(404).json({
        message: 'Manuscript not found.',
      });
    }

    if (manuscript.CurrentStatus !== 'RevisionRequired') {
      await cleanupUploadedFiles();
      return res.status(409).json({
        message: 'You can only submit a revision when the manuscript status is RevisionRequired.',
      });
    }

    const currentVersion = manuscript.CurrentVersion || 1;
    const nextVersion = currentVersion + 1;

    const existingVerRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, nextVersion)
      .query(`
        SELECT VersionID
        FROM ManuscriptVersions
        WHERE ManuscriptID = @ManuscriptID
          AND VersionNumber = @VersionNumber
      `);

    if (existingVerRes.recordset.length > 0) {
      await cleanupUploadedFiles();
      return res.status(409).json({
        message: 'This revision version already exists.',
      });
    }

    const origVerRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .query(`
        SELECT FilePath
        FROM ManuscriptVersions
        WHERE ManuscriptID = @ManuscriptID
          AND VersionNumber = 1
      `);

    const originalVersion = origVerRes.recordset[0];
    if (!originalVersion || !originalVersion.FilePath) {
      await cleanupUploadedFiles();
      return res.status(409).json({
        message: 'The original manuscript file could not be found.',
      });
    }

    const revisedFilePath = toRelativeUploadPath(revisedFile.path);
    const responseFilePath = toRelativeUploadPath(responseFile.path);
    const originalFilePath = originalVersion.FilePath;
    const responseNote = AuthorResponseNote?.trim() || null;

    transaction = new sql.Transaction(pool);
    await transaction.begin();

    const verInsertRes = await new sql.Request(transaction)
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, nextVersion)
      .input('FilePath', sql.NVarChar, revisedFilePath)
      .input('OriginalFilePath', sql.NVarChar, originalFilePath)
      .input('ResponseFilePath', sql.NVarChar, responseFilePath)
      .input('HighlightedFilePath', sql.NVarChar, responseFilePath)
      .input('AuthorResponseNote', sql.NVarChar, responseNote)
      .query(`
        INSERT INTO ManuscriptVersions (ManuscriptID, VersionNumber, FilePath, OriginalFilePath, ResponseFilePath, HighlightedFilePath, AuthorResponseNote)
        OUTPUT INSERTED.*
        VALUES (@ManuscriptID, @VersionNumber, @FilePath, @OriginalFilePath, @ResponseFilePath, @HighlightedFilePath, @AuthorResponseNote)
      `);

    const msUpdateRes = await new sql.Request(transaction)
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('CurrentVersion', sql.Int, nextVersion)
      .query(`
        UPDATE Manuscripts
        SET CurrentVersion = @CurrentVersion,
            CurrentStatus = 'Submitted'
        OUTPUT INSERTED.*
        WHERE ManuscriptID = @ManuscriptID
      `);

    await new sql.Request(transaction)
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('Status', sql.NVarChar, 'Submitted')
      .input(
        'Remarks',
        sql.NVarChar,
        responseNote
          ? `Revision version ${nextVersion} submitted. ${responseNote}`
          : `Revision version ${nextVersion} submitted.`
      )
      .input('UpdatedBy', sql.Int, authorId)
      .query(`
        INSERT INTO ManuscriptHistory (ManuscriptID, Status, Remarks, UpdatedBy)
        VALUES (@ManuscriptID, @Status, @Remarks, @UpdatedBy)
      `);

    if (manuscript.AssignedEditorID) {
      await new sql.Request(transaction)
        .input('UserID', sql.Int, manuscript.AssignedEditorID)
        .input('Title', sql.NVarChar, 'Revised Manuscript Submitted')
        .input(
          'Message',
          sql.NVarChar,
          `A revised version (Version ${nextVersion}) of "${manuscript.Title}" has been submitted.`
        )
        .input('RelatedManuscriptID', sql.Int, manuscriptId)
        .input('TargetType', sql.NVarChar, 'Manuscript')
        .input('TargetID', sql.Int, manuscriptId)
        .query(`
          INSERT INTO Notifications (UserID, Title, Message, RelatedManuscriptID, TargetType, TargetID)
          VALUES (@UserID, @Title, @Message, @RelatedManuscriptID, @TargetType, @TargetID)
        `);
    }

    await transaction.commit();

    return res.status(201).json({
      message: 'Revised manuscript submitted successfully.',
      version: verInsertRes.recordset[0],
      manuscript: msUpdateRes.recordset[0],
    });
  } catch (error) {
    if (transaction) {
      try {
        await transaction.rollback();
      } catch (_) {}
    }
    await cleanupUploadedFiles();
    console.error('Submit revision error:', error);
    return res.status(500).json({
      message: 'Failed to submit revised manuscript.',
      error: error.message,
    });
  }
};

// 5. GET /api/manuscripts/:id/versions/:versionNumber/files/:fileType
const downloadManuscriptVersionFile = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    const versionNumber = parseId(req.params.versionNumber);
    const { fileType } = req.params;
    const authorId = req.user.UserID;

    if (!manuscriptId || !versionNumber) {
      return res.status(400).json({
        message: 'Invalid manuscript or version ID.',
      });
    }

    if (!['original', 'manuscript', 'response'].includes(fileType)) {
      return res.status(400).json({
        message: 'Invalid file type.',
      });
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('MainAuthorID', sql.Int, authorId)
      .query(`
        SELECT ManuscriptID
        FROM Manuscripts
        WHERE ManuscriptID = @ManuscriptID
          AND MainAuthorID = @MainAuthorID
      `);

    if (msRes.recordset.length === 0) {
      return res.status(404).json({
        message: 'Manuscript not found.',
      });
    }

    // Original manuscript always comes from Version 1
    const requestedVersion = fileType === 'original' ? 1 : versionNumber;

    const verRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, requestedVersion)
      .query(`
        SELECT FilePath, OriginalFilePath, ResponseFilePath, HighlightedFilePath
        FROM ManuscriptVersions
        WHERE ManuscriptID = @ManuscriptID
          AND VersionNumber = @VersionNumber
      `);

    const version = verRes.recordset[0];
    if (!version) {
      return res.status(404).json({
        message: 'Manuscript version not found.',
      });
    }

    let storedPath = null;
    if (fileType === 'original') {
      storedPath = version.OriginalFilePath || version.FilePath;
    } else if (fileType === 'manuscript') {
      storedPath = version.FilePath;
    } else if (fileType === 'response') {
      storedPath = version.ResponseFilePath || version.HighlightedFilePath;
    }

    if (!storedPath) {
      return res.status(404).json({
        message: 'Requested document is not available.',
      });
    }

    const cleanRelative = storedPath.replace(/^\/+/, '');
    const rootDirectory = path.resolve(process.cwd());
    const absolutePath = path.resolve(rootDirectory, cleanRelative);
    const relativePath = path.relative(rootDirectory, absolutePath);

    if (relativePath.startsWith('..') || path.isAbsolute(relativePath)) {
      return res.status(403).json({
        message: 'Invalid document path.',
      });
    }

    await fs.access(absolutePath);

    return res.download(absolutePath, path.basename(absolutePath), (error) => {
      if (error) {
        console.error('Document download error:', error);
        if (!res.headersSent) {
          res.status(500).json({
            message: 'Unable to download document.',
          });
        }
      }
    });
  } catch (error) {
    if (error.code === 'ENOENT') {
      return res.status(404).json({
        message: 'Document file not found on the server.',
      });
    }
    console.error('Download manuscript file error:', error);
    return res.status(500).json({
      message: 'Failed to download document.',
      error: error.message,
    });
  }
};

module.exports = {
  submitManuscript,
  getMyManuscripts,
  getMyManuscriptById,
  submitRevision,
  downloadManuscriptVersionFile,
};