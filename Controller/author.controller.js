const path = require('path');
const fsPromises = require('fs/promises');
const { sql, poolPromise } = require('../db');

const parseId = (value) => {
  const id = Number(value);
  return Number.isInteger(id) && id > 0 ? id : null;
};

async function cleanupUploadedFiles(...files) {
  for (const f of files) {
    if (f && f.path) {
      try {
        await fsPromises.unlink(f.path);
      } catch (_) {}
    }
  }
}

// 1. GET /api/author/publications
// Groupmate logic: Only Live venues with an assigned Editor where this Author hasn't submitted yet
const getAuthorPublications = async (req, res) => {
  try {
    const authorId = req.user.UserID;
    const pool = await poolPromise;

    const result = await pool.request()
      .input('AuthorID', sql.Int, authorId)
      .query(`
        SELECT
          p.PublicationID,
          p.Title,
          p.Type,
          p.ISSN_or_Code,
          p.ResearchDomain,
          p.ConferenceDeadline,
          p.Status,
          p.AssignedEditorID,
          p.CreatedAt
        FROM Publications p
        WHERE p.Status = 'Live'
          AND p.AssignedEditorID IS NOT NULL
          AND NOT EXISTS (
            SELECT 1
            FROM Manuscripts m
            WHERE m.PublicationID = p.PublicationID
              AND m.MainAuthorID = @AuthorID
          )
        ORDER BY p.CreatedAt DESC, p.PublicationID DESC
      `);

    return res.status(200).json({
      count: result.recordset.length,
      publications: result.recordset,
    });
  } catch (error) {
    console.error('Get author publications error:', error);
    return res.status(500).json({
      message: 'Failed to fetch available publications.',
      error: error.message,
    });
  }
};

// 2. GET /api/author/manuscripts
const getAuthorManuscripts = async (req, res) => {
  try {
    const pool = await poolPromise;
    const result = await pool.request()
      .input('AuthorID', sql.Int, req.user.UserID)
      .query(`
        SELECT
          m.*,
          p.Title AS PublicationTitle,
          p.Type AS PublicationType,
          p.ResearchDomain
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE m.MainAuthorID = @AuthorID
        ORDER BY m.SubmittedDate DESC
      `);

    const manuscripts = result.recordset.map((row) => ({
      ...row,
      Publication: {
        PublicationID: row.PublicationID,
        Title: row.PublicationTitle,
        Type: row.PublicationType,
        ResearchDomain: row.ResearchDomain,
      },
    }));

    return res.status(200).json({
      count: manuscripts.length,
      manuscripts,
    });
  } catch (error) {
    console.error('Get author manuscripts error:', error);
    return res.status(500).json({
      message: 'Failed to load manuscripts.',
      error: error.message,
    });
  }
};

// 3. GET /api/author/manuscripts/:id
const getAuthorManuscriptById = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    if (!manuscriptId) {
      return res.status(400).json({ message: 'Invalid manuscript ID.' });
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('AuthorID', sql.Int, req.user.UserID)
      .query(`
        SELECT
          m.*,
          p.Title AS PublicationTitle,
          p.Type AS PublicationType,
          p.ResearchDomain
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE m.ManuscriptID = @ManuscriptID
          AND m.MainAuthorID = @AuthorID
      `);

    const row = msRes.recordset[0];
    if (!row) {
      return res.status(404).json({ message: 'Manuscript not found.' });
    }

    const [coRes, verRes, histRes, revRes] = await Promise.all([
      pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query('SELECT * FROM ManuscriptCoAuthors WHERE ManuscriptID = @ManuscriptID ORDER BY AuthorOrder ASC'),
      pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query('SELECT * FROM ManuscriptVersions WHERE ManuscriptID = @ManuscriptID ORDER BY VersionNumber ASC'),
      pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query(`
          SELECT h.*, u.FullName AS UpdatedByName, u.Role AS UpdatedByRole
          FROM ManuscriptHistory h
          LEFT JOIN Users u ON h.UpdatedBy = u.UserID
          WHERE h.ManuscriptID = @ManuscriptID
          ORDER BY h.Timestamp ASC
        `),
      // Only public reviewer comments (ConfidentialCommentsForEditor hidden from Author)
      pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query(`
          SELECT ra.VersionNumber, r.ReviewID, r.Score, r.CommentsForAuthor, r.Recommendation, r.SubmittedDate
          FROM Reviews r
          INNER JOIN ReviewAssignments ra ON r.AssignmentID = ra.AssignmentID
          WHERE ra.ManuscriptID = @ManuscriptID
          ORDER BY ra.VersionNumber DESC, r.SubmittedDate ASC
        `),
    ]);

    let revisionCommentResponses = [];
    try {
      const respRes = await pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query('SELECT * FROM RevisionCommentResponses WHERE ManuscriptID = @ManuscriptID ORDER BY VersionNumber DESC, ResponseID ASC');
      revisionCommentResponses = respRes.recordset;
    } catch {
      revisionCommentResponses = [];
    }

    const manuscript = {
      ...row,
      Publication: {
        PublicationID: row.PublicationID,
        Title: row.PublicationTitle,
        Type: row.PublicationType,
        ResearchDomain: row.ResearchDomain,
      },
      ManuscriptCoAuthors: coRes.recordset,
      ManuscriptVersions: verRes.recordset,
      ManuscriptHistory: histRes.recordset,
      Reviews: revRes.recordset,
      RevisionCommentResponses: revisionCommentResponses,
    };

    return res.status(200).json({ manuscript });
  } catch (error) {
    console.error('Get author manuscript details error:', error);
    return res.status(500).json({
      message: 'Failed to load manuscript details.',
      error: error.message,
    });
  }
};

// 4A. GET /api/author/manuscripts/:id/versions/:versionNumber/file
const downloadAuthorManuscriptVersion = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    const versionNumber = parseId(req.params.versionNumber);
    const fileType = req.query.fileType ? String(req.query.fileType).trim() : 'manuscript';

    if (!manuscriptId || !versionNumber) {
      return res.status(400).json({ message: 'Invalid manuscript ID or version number.' });
    }

    const pool = await poolPromise;
    const verRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, versionNumber)
      .input('AuthorID', sql.Int, req.user.UserID)
      .query(`
        SELECT mv.FilePath, mv.OriginalFilePath, mv.ResponseFilePath, mv.HighlightedFilePath
        FROM ManuscriptVersions mv
        INNER JOIN Manuscripts m ON mv.ManuscriptID = m.ManuscriptID
        WHERE mv.ManuscriptID = @ManuscriptID
          AND mv.VersionNumber = @VersionNumber
          AND m.MainAuthorID = @AuthorID
      `);

    const version = verRes.recordset[0];
    if (!version) {
      return res.status(404).json({ message: 'Manuscript version not found.' });
    }

    let targetPath = version.FilePath;
    if (fileType === 'original') {
      targetPath = version.OriginalFilePath || version.FilePath;
    } else if (fileType === 'response') {
      targetPath = version.ResponseFilePath || version.HighlightedFilePath;
    }

    if (!targetPath) {
      return res.status(404).json({ message: 'Requested document file not found.' });
    }

    const relativePath = targetPath.replace(/^\/+/, '');
    const uploadDirectory = path.resolve(process.cwd(), 'uploads', 'manuscripts');
    const absoluteFilePath = path.resolve(process.cwd(), relativePath);

    if (!absoluteFilePath.startsWith(uploadDirectory + path.sep)) {
      return res.status(403).json({ message: 'Invalid manuscript file path.' });
    }

    await fsPromises.access(absoluteFilePath);
    return res.download(absoluteFilePath, path.basename(absoluteFilePath));
  } catch (error) {
    if (error.code === 'ENOENT') {
      return res.status(404).json({ message: 'Manuscript file not found on the server.' });
    }
    console.error('Download author manuscript error:', error);
    return res.status(500).json({
      message: 'Failed to download manuscript.',
      error: error.message,
    });
  }
};

// 4B. GET /api/author/manuscripts/:id/versions/:versionNumber/highlighted-file
const downloadAuthorHighlightedVersion = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    const versionNumber = parseId(req.params.versionNumber);

    if (!manuscriptId || !versionNumber) {
      return res.status(400).json({ message: 'Invalid manuscript ID or version number.' });
    }

    const pool = await poolPromise;
    const verRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, versionNumber)
      .input('AuthorID', sql.Int, req.user.UserID)
      .query(`
        SELECT mv.HighlightedFilePath, mv.ResponseFilePath
        FROM ManuscriptVersions mv
        INNER JOIN Manuscripts m ON mv.ManuscriptID = m.ManuscriptID
        WHERE mv.ManuscriptID = @ManuscriptID
          AND mv.VersionNumber = @VersionNumber
          AND m.MainAuthorID = @AuthorID
      `);

    const version = verRes.recordset[0];
    const targetPath = version?.HighlightedFilePath || version?.ResponseFilePath;

    if (!targetPath) {
      return res.status(404).json({
        message: 'Highlighted comments revision file not found for this version.',
      });
    }

    const relativePath = targetPath.replace(/^\/+/, '');
    const uploadDirectory = path.resolve(process.cwd(), 'uploads', 'manuscripts');
    const absoluteFilePath = path.resolve(process.cwd(), relativePath);

    if (!absoluteFilePath.startsWith(uploadDirectory + path.sep)) {
      return res.status(403).json({ message: 'Invalid highlighted file path.' });
    }

    await fsPromises.access(absoluteFilePath);
    return res.download(absoluteFilePath, path.basename(absoluteFilePath));
  } catch (error) {
    if (error.code === 'ENOENT') {
      return res.status(404).json({ message: 'Highlighted file not found on the server.' });
    }
    console.error('Download highlighted file error:', error);
    return res.status(500).json({
      message: 'Failed to download highlighted revision.',
      error: error.message,
    });
  }
};

// 5. POST /api/author/manuscripts
const submitManuscript = async (req, res) => {
  let transaction;
  try {
    const { PublicationID, Title, Abstract, Keywords, CoAuthors } = req.body;
    const publicationId = parseId(PublicationID);

    if (!req.file) {
      return res.status(400).json({ message: 'Manuscript file (PDF/DOCX) is required.' });
    }

    if (!publicationId || !Title || !String(Title).trim() || !Abstract || !String(Abstract).trim()) {
      await cleanupUploadedFiles(req.file);
      return res.status(400).json({ message: 'PublicationID, Title, and Abstract are required.' });
    }

    let parsedCoAuthors = [];
    if (CoAuthors) {
      try {
        parsedCoAuthors = typeof CoAuthors === 'string' ? JSON.parse(CoAuthors) : CoAuthors;
      } catch {
        await cleanupUploadedFiles(req.file);
        return res.status(400).json({ message: 'CoAuthors must be a valid JSON array.' });
      }
    }

    const pool = await poolPromise;
    const pubRes = await pool.request()
      .input('PublicationID', sql.Int, publicationId)
      .query(`
        SELECT PublicationID, Title, Status, AssignedEditorID, AssignedAdministratorID
        FROM Publications
        WHERE PublicationID = @PublicationID
      `);

    const publication = pubRes.recordset[0];
    if (!publication) {
      await cleanupUploadedFiles(req.file);
      return res.status(404).json({ message: 'Selected publication not found.' });
    }

    if (publication.Status !== 'Live' || !publication.AssignedEditorID) {
      await cleanupUploadedFiles(req.file);
      return res.status(400).json({ message: 'This publication is not currently open for submissions.' });
    }

    // Prevent duplicate submission by the same author to the same publication
    const dupCheck = await pool.request()
      .input('PublicationID', sql.Int, publicationId)
      .input('MainAuthorID', sql.Int, req.user.UserID)
      .query(`
        SELECT ManuscriptID
        FROM Manuscripts
        WHERE PublicationID = @PublicationID AND MainAuthorID = @MainAuthorID
      `);

    if (dupCheck.recordset.length > 0) {
      await cleanupUploadedFiles(req.file);
      return res.status(409).json({ message: 'You have already submitted a manuscript to this publication.' });
    }

    transaction = new sql.Transaction(pool);
    await transaction.begin();

    const msInsert = await new sql.Request(transaction)
      .input('PublicationID', sql.Int, publicationId)
      .input('MainAuthorID', sql.Int, req.user.UserID)
      .input('Title', sql.NVarChar, String(Title).trim())
      .input('Abstract', sql.NVarChar, String(Abstract).trim())
      .input('Keywords', sql.NVarChar, Keywords ? String(Keywords).trim() : null)
      .query(`
        INSERT INTO Manuscripts (PublicationID, MainAuthorID, Title, Abstract, Keywords, CurrentVersion, CurrentStatus)
        OUTPUT INSERTED.*
        VALUES (@PublicationID, @MainAuthorID, @Title, @Abstract, @Keywords, 1, 'Submitted')
      `);

    const manuscript = msInsert.recordset[0];
    const relativeFilePath = `/uploads/manuscripts/${req.file.filename}`;

    await new sql.Request(transaction)
      .input('ManuscriptID', sql.Int, manuscript.ManuscriptID)
      .input('VersionNumber', sql.Int, 1)
      .input('FilePath', sql.NVarChar, relativeFilePath)
      .input('OriginalFilePath', sql.NVarChar, relativeFilePath)
      .query(`
        INSERT INTO ManuscriptVersions (ManuscriptID, VersionNumber, FilePath, OriginalFilePath)
        VALUES (@ManuscriptID, @VersionNumber, @FilePath, @OriginalFilePath)
      `);

    if (Array.isArray(parsedCoAuthors)) {
      for (let i = 0; i < parsedCoAuthors.length; i++) {
        const ca = parsedCoAuthors[i];
        if (ca && ca.FullName && ca.Email) {
          await new sql.Request(transaction)
            .input('ManuscriptID', sql.Int, manuscript.ManuscriptID)
            .input('FullName', sql.NVarChar, String(ca.FullName).trim())
            .input('Email', sql.NVarChar, String(ca.Email).trim())
            .input('Affiliation', sql.NVarChar, ca.Affiliation ? String(ca.Affiliation).trim() : null)
            .input('AuthorOrder', sql.Int, ca.AuthorOrder || i + 2)
            .query(`
              INSERT INTO ManuscriptCoAuthors (ManuscriptID, FullName, Email, Affiliation, AuthorOrder)
              VALUES (@ManuscriptID, @FullName, @Email, @Affiliation, @AuthorOrder)
            `);
        }
      }
    }

    await new sql.Request(transaction)
      .input('ManuscriptID', sql.Int, manuscript.ManuscriptID)
      .input('Status', sql.NVarChar, 'Submitted')
      .input('Remarks', sql.NVarChar, 'Initial manuscript submitted by author.')
      .input('UpdatedBy', sql.Int, req.user.UserID)
      .query(`
        INSERT INTO ManuscriptHistory (ManuscriptID, Status, Remarks, UpdatedBy)
        VALUES (@ManuscriptID, @Status, @Remarks, @UpdatedBy)
      `);

    const notifyUserId = publication.AssignedEditorID || publication.AssignedAdministratorID;

    if (notifyUserId) {
      await new sql.Request(transaction)
        .input('UserID', sql.Int, notifyUserId)
        .input('Title', sql.NVarChar, 'New Manuscript Submitted')
        .input('Message', sql.NVarChar, `New manuscript "${manuscript.Title}" submitted to "${publication.Title}".`)
        .input('RelatedManuscriptID', sql.Int, manuscript.ManuscriptID)
        .input('TargetType', sql.NVarChar, 'Manuscript')
        .input('TargetID', sql.Int, manuscript.ManuscriptID)
        .query(`
          INSERT INTO Notifications (UserID, Title, Message, RelatedManuscriptID, TargetType, TargetID)
          VALUES (@UserID, @Title, @Message, @RelatedManuscriptID, @TargetType, @TargetID)
        `);
    }

    await transaction.commit();
    return res.status(201).json({
      message: 'Manuscript submitted successfully.',
      manuscript,
    });
  } catch (error) {
    if (transaction) {
      try {
        await transaction.rollback();
      } catch (_) {}
    }
    await cleanupUploadedFiles(req.file);
    console.error('Submit manuscript error:', error);
    return res.status(500).json({
      message: 'Failed to submit manuscript.',
      error: error.message,
    });
  }
};

// 6. GET /api/author/manuscripts/:id/reviewer-comments
const getReviewerComments = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    if (!manuscriptId) {
      return res.status(400).json({ message: 'Invalid manuscript ID.' });
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('AuthorID', sql.Int, req.user.UserID)
      .query(`
        SELECT ManuscriptID, Title, CurrentVersion, CurrentStatus
        FROM Manuscripts
        WHERE ManuscriptID = @ManuscriptID AND MainAuthorID = @AuthorID
      `);

    const manuscript = msRes.recordset[0];
    if (!manuscript) {
      return res.status(404).json({ message: 'Manuscript not found.' });
    }

    const revRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, manuscript.CurrentVersion)
      .query(`
        SELECT r.ReviewID, r.Score, r.CommentsForAuthor, r.Recommendation, r.SubmittedDate
        FROM Reviews r
        INNER JOIN ReviewAssignments ra ON r.AssignmentID = ra.AssignmentID
        WHERE ra.ManuscriptID = @ManuscriptID
          AND ra.VersionNumber = @VersionNumber
        ORDER BY r.ReviewID ASC
      `);

    return res.status(200).json({
      manuscript,
      comments: revRes.recordset,
    });
  } catch (error) {
    console.error('Get reviewer comments error:', error);
    return res.status(500).json({
      message: 'Failed to load reviewer comments.',
      error: error.message,
    });
  }
};

// 7. POST /api/author/manuscripts/:id/revise
const submitRevision = async (req, res) => {
  let transaction;
  const revisedMainFile = req.files?.file?.[0];
  const highlightedRevisionFile = req.files?.highlightedFile?.[0];
  const separateResponseFile = req.files?.responseFile?.[0];

  try {
    const manuscriptId = parseId(req.params.id);
    const { AuthorResponseNote, commentResponses } = req.body;

    if (!manuscriptId) {
      await cleanupUploadedFiles(revisedMainFile, highlightedRevisionFile, separateResponseFile);
      return res.status(400).json({ message: 'Invalid manuscript ID.' });
    }

    if (!revisedMainFile) {
      await cleanupUploadedFiles(revisedMainFile, highlightedRevisionFile, separateResponseFile);
      return res.status(400).json({ message: 'Clean Revised Manuscript (PDF/DOCX) is required.' });
    }

    if (!highlightedRevisionFile && !separateResponseFile) {
      await cleanupUploadedFiles(revisedMainFile, highlightedRevisionFile, separateResponseFile);
      return res.status(400).json({ message: 'Revision with Highlighted Comments / Response file (PDF/DOCX) is required.' });
    }

    let parsedResponses = [];
    if (commentResponses !== undefined && commentResponses !== null && commentResponses !== '') {
      try {
        parsedResponses = typeof commentResponses === 'string' ? JSON.parse(commentResponses) : commentResponses;
      } catch {
        await cleanupUploadedFiles(revisedMainFile, highlightedRevisionFile, separateResponseFile);
        return res.status(400).json({ message: 'commentResponses must be a valid JSON array.' });
      }
    }

    if (!Array.isArray(parsedResponses) || parsedResponses.length === 0) {
      await cleanupUploadedFiles(revisedMainFile, highlightedRevisionFile, separateResponseFile);
      return res.status(400).json({
        message: 'You must highlight at least one reviewer comment and provide your response before submitting a revision.',
      });
    }

    for (const item of parsedResponses) {
      if (
        !item.highlightedComment ||
        !String(item.highlightedComment).trim() ||
        !item.authorResponse ||
        !String(item.authorResponse).trim()
      ) {
        await cleanupUploadedFiles(revisedMainFile, highlightedRevisionFile, separateResponseFile);
        return res.status(400).json({
          message: 'Each highlighted comment must include both highlightedComment and authorResponse.',
        });
      }
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('AuthorID', sql.Int, req.user.UserID)
      .query(`
        SELECT ManuscriptID, PublicationID, Title, CurrentVersion, CurrentStatus
        FROM Manuscripts
        WHERE ManuscriptID = @ManuscriptID AND MainAuthorID = @AuthorID
      `);

    const manuscript = msRes.recordset[0];
    if (!manuscript) {
      await cleanupUploadedFiles(revisedMainFile, highlightedRevisionFile, separateResponseFile);
      return res.status(404).json({ message: 'Manuscript not found.' });
    }

    if (manuscript.CurrentStatus !== 'RevisionRequired') {
      await cleanupUploadedFiles(revisedMainFile, highlightedRevisionFile, separateResponseFile);
      return res.status(409).json({
        message: 'Revision can only be submitted when status is RevisionRequired.',
      });
    }

    // Fetch v1 FilePath so OriginalFilePath is preserved on the new version row
    const v1Res = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .query('SELECT FilePath FROM ManuscriptVersions WHERE ManuscriptID = @ManuscriptID AND VersionNumber = 1');

    const originalFilePath = v1Res.recordset[0]?.FilePath || null;
    const nextVersion = (manuscript.CurrentVersion || 1) + 1;
    const relativeFilePath = `/uploads/manuscripts/${revisedMainFile.filename}`;
    const relativeHighlightedPath = highlightedRevisionFile
      ? `/uploads/manuscripts/${highlightedRevisionFile.filename}`
      : null;
    const relativeResponsePath = separateResponseFile
      ? `/uploads/manuscripts/${separateResponseFile.filename}`
      : relativeHighlightedPath;

    transaction = new sql.Transaction(pool);
    await transaction.begin();

    for (const item of parsedResponses) {
      const reviewId = item.reviewId ? parseInt(item.reviewId, 10) : null;
      await new sql.Request(transaction)
        .input('ManuscriptID', sql.Int, manuscriptId)
        .input('VersionNumber', sql.Int, nextVersion)
        .input('ReviewID', sql.Int, Number.isInteger(reviewId) ? reviewId : null)
        .input('HighlightedComment', sql.NVarChar, String(item.highlightedComment).trim())
        .input('AuthorResponse', sql.NVarChar, String(item.authorResponse).trim())
        .query(`
          INSERT INTO RevisionCommentResponses (ManuscriptID, VersionNumber, ReviewID, HighlightedComment, AuthorResponse)
          VALUES (@ManuscriptID, @VersionNumber, @ReviewID, @HighlightedComment, @AuthorResponse)
        `);
    }

    await new sql.Request(transaction)
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, nextVersion)
      .input('FilePath', sql.NVarChar, relativeFilePath)
      .input('OriginalFilePath', sql.NVarChar, originalFilePath)
      .input('ResponseFilePath', sql.NVarChar, relativeResponsePath)
      .input('HighlightedFilePath', sql.NVarChar, relativeHighlightedPath)
      .input('AuthorResponseNote', sql.NVarChar, AuthorResponseNote ? String(AuthorResponseNote).trim() : null)
      .query(`
        INSERT INTO ManuscriptVersions (ManuscriptID, VersionNumber, FilePath, OriginalFilePath, ResponseFilePath, HighlightedFilePath, AuthorResponseNote)
        VALUES (@ManuscriptID, @VersionNumber, @FilePath, @OriginalFilePath, @ResponseFilePath, @HighlightedFilePath, @AuthorResponseNote)
      `);

    await new sql.Request(transaction)
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('NextVersion', sql.Int, nextVersion)
      .query(`
        UPDATE Manuscripts
        SET CurrentVersion = @NextVersion, CurrentStatus = 'RevisionSubmitted'
        WHERE ManuscriptID = @ManuscriptID
      `);

    await new sql.Request(transaction)
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('Status', sql.NVarChar, 'RevisionSubmitted')
      .input(
        'Remarks',
        sql.NVarChar,
        `Version ${nextVersion} submitted with ${parsedResponses.length} response(s).`
      )
      .input('UpdatedBy', sql.Int, req.user.UserID)
      .query(`
        INSERT INTO ManuscriptHistory (ManuscriptID, Status, Remarks, UpdatedBy)
        VALUES (@ManuscriptID, @Status, @Remarks, @UpdatedBy)
      `);

    const pubOwnerRes = await new sql.Request(transaction)
      .input('PublicationID', sql.Int, manuscript.PublicationID)
      .query(`
        SELECT AssignedEditorID, AssignedAdministratorID
        FROM Publications
        WHERE PublicationID = @PublicationID
      `);

    const notifyEditorId =
      pubOwnerRes.recordset[0]?.AssignedEditorID ||
      pubOwnerRes.recordset[0]?.AssignedAdministratorID;

    if (notifyEditorId) {
      await new sql.Request(transaction)
        .input('UserID', sql.Int, notifyEditorId)
        .input('Title', sql.NVarChar, 'Revised Manuscript Submitted')
        .input(
          'Message',
          sql.NVarChar,
          `Revised manuscript (v${nextVersion}) submitted for "${manuscript.Title}".`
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
      message: `Revision v${nextVersion} submitted successfully.`,
      versionNumber: nextVersion,
      currentStatus: 'RevisionSubmitted',
    });
  } catch (error) {
    if (transaction) {
      try {
        await transaction.rollback();
      } catch (_) {}
    }
    await cleanupUploadedFiles(revisedMainFile, highlightedRevisionFile, separateResponseFile);
    console.error('Submit revision error:', error);
    return res.status(500).json({
      message: 'Failed to submit revision.',
      error: error.message,
    });
  }
};

module.exports = {
  getAuthorPublications,
  getAuthorManuscripts,
  getAuthorManuscriptById,
  downloadAuthorManuscriptVersion,
  downloadAuthorHighlightedVersion,
  submitManuscript,
  getReviewerComments,
  submitRevision,
};