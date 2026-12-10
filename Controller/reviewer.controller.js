const path = require('path');
const fs = require('fs/promises');
const { sql, poolPromise } = require('../db');

const parseId = (value) => {
  const id = Number(value);
  return Number.isInteger(id) && id > 0 ? id : null;
};

const parseAllowedDocs = (raw) => {
  if (!raw) return [];
  if (Array.isArray(raw)) return raw;
  return String(raw)
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
};

// 1. GET /api/reviewer/assignments
const getMyAssignments = async (req, res) => {
  try {
    const pool = await poolPromise;
    const result = await pool.request()
      .input('ReviewerID', sql.Int, req.user.UserID)
      .query(`
        SELECT
          ra.AssignmentID,
          ra.ManuscriptID,
          ra.VersionNumber,
          ra.ReviewerID,
          ra.DueDate,
          ra.AssignmentStatus,
          ra.AssignedDate,
          ra.AllowedDocuments,
          m.Title AS ManuscriptTitle,
          m.Abstract,
          m.Keywords,
          m.CurrentStatus,
          p.PublicationID,
          p.Title AS PublicationTitle,
          p.Type AS PublicationType,
          p.ResearchDomain AS PublicationResearchDomain,
          r.ReviewID,
          r.Score,
          r.Recommendation,
          r.SubmittedDate
        FROM ReviewAssignments ra
        INNER JOIN Manuscripts m ON ra.ManuscriptID = m.ManuscriptID
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        LEFT JOIN Reviews r ON ra.AssignmentID = r.AssignmentID
        WHERE ra.ReviewerID = @ReviewerID
        ORDER BY ra.AssignedDate DESC
      `);

    const assignments = result.recordset.map((row) => ({
      AssignmentID: row.AssignmentID,
      ManuscriptID: row.ManuscriptID,
      VersionNumber: row.VersionNumber,
      ReviewerID: row.ReviewerID,
      DueDate: row.DueDate,
      AssignmentStatus: row.AssignmentStatus,
      AssignedDate: row.AssignedDate,
      AllowedDocuments: parseAllowedDocs(row.AllowedDocuments),
      Manuscript: {
        ManuscriptID: row.ManuscriptID,
        Title: row.ManuscriptTitle,
        Abstract: row.Abstract,
        Keywords: row.Keywords,
        CurrentStatus: row.CurrentStatus,
        Publication: {
          PublicationID: row.PublicationID,
          Title: row.PublicationTitle,
          Type: row.PublicationType,
          ResearchDomain: row.PublicationResearchDomain,
        },
      },
      Reviews: row.ReviewID
        ? [
            {
              ReviewID: row.ReviewID,
              Score: row.Score,
              Recommendation: row.Recommendation,
              SubmittedDate: row.SubmittedDate,
            },
          ]
        : [],
    }));

    return res.status(200).json({
      count: assignments.length,
      assignments,
    });
  } catch (error) {
    console.error('Get reviewer assignments error:', error);
    return res.status(500).json({
      message: 'Failed to fetch assignments.',
      error: error.message,
    });
  }
};

// 2. GET /api/reviewer/assignments/:id
const getAssignmentById = async (req, res) => {
  try {
    const assignmentId = parseId(req.params.id);
    if (!assignmentId) {
      return res.status(400).json({
        message: 'Invalid assignment ID.',
      });
    }

    const pool = await poolPromise;
    const assignRes = await pool.request()
      .input('AssignmentID', sql.Int, assignmentId)
      .input('ReviewerID', sql.Int, req.user.UserID)
      .query(`
        SELECT
          ra.AssignmentID,
          ra.ManuscriptID,
          ra.VersionNumber,
          ra.ReviewerID,
          ra.DueDate,
          ra.AssignmentStatus,
          ra.AssignedDate,
          ra.AllowedDocuments,
          m.PublicationID AS MsPublicationID,
          m.MainAuthorID,
          m.Title AS ManuscriptTitle,
          m.Abstract,
          m.Keywords,
          m.CurrentVersion,
          m.CurrentStatus,
          m.SubmittedDate AS ManuscriptSubmittedDate,
          p.PublicationID,
          p.Title AS PublicationTitle,
          p.Type AS PublicationType,
          p.ResearchDomain AS PublicationResearchDomain
        FROM ReviewAssignments ra
        INNER JOIN Manuscripts m ON ra.ManuscriptID = m.ManuscriptID
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE ra.AssignmentID = @AssignmentID
          AND ra.ReviewerID = @ReviewerID
      `);

    const row = assignRes.recordset[0];
    if (!row) {
      return res.status(404).json({
        message: 'Assignment not found.',
      });
    }

    const [verRes, revRes] = await Promise.all([
      pool.request()
        .input('ManuscriptID', sql.Int, row.ManuscriptID)
        .input('VersionNumber', sql.Int, row.VersionNumber)
        .query(`
          SELECT VersionID, VersionNumber, UploadedAt, AuthorResponseNote
          FROM ManuscriptVersions
          WHERE ManuscriptID = @ManuscriptID
            AND VersionNumber = @VersionNumber
        `),
      pool.request()
        .input('AssignmentID', sql.Int, assignmentId)
        .query(`
          SELECT ReviewID, Score, CommentsForAuthor, Recommendation, SubmittedDate
          FROM Reviews
          WHERE AssignmentID = @AssignmentID
        `),
    ]);

    return res.status(200).json({
      assignment: {
        AssignmentID: row.AssignmentID,
        ManuscriptID: row.ManuscriptID,
        VersionNumber: row.VersionNumber,
        ReviewerID: row.ReviewerID,
        DueDate: row.DueDate,
        AssignmentStatus: row.AssignmentStatus,
        AssignedDate: row.AssignedDate,
        AllowedDocuments: parseAllowedDocs(row.AllowedDocuments),
        Manuscript: {
          ManuscriptID: row.ManuscriptID,
          PublicationID: row.MsPublicationID,
          MainAuthorID: row.MainAuthorID,
          Title: row.ManuscriptTitle,
          Abstract: row.Abstract,
          Keywords: row.Keywords,
          CurrentVersion: row.CurrentVersion,
          CurrentStatus: row.CurrentStatus,
          SubmittedDate: row.ManuscriptSubmittedDate,
          Publication: {
            PublicationID: row.PublicationID,
            Title: row.PublicationTitle,
            Type: row.PublicationType,
            ResearchDomain: row.PublicationResearchDomain,
          },
          ManuscriptVersions: verRes.recordset,
        },
        Reviews: revRes.recordset,
      },
    });
  } catch (error) {
    console.error('Get assignment details error:', error);
    return res.status(500).json({
      message: 'Failed to fetch assignment details.',
      error: error.message,
    });
  }
};

// 3. PATCH /api/reviewer/assignments/:id/accept
const acceptAssignment = async (req, res) => {
  try {
    const assignmentId = parseId(req.params.id);
    if (!assignmentId) {
      return res.status(400).json({
        message: 'Invalid assignment ID.',
      });
    }

    const pool = await poolPromise;
    const checkRes = await pool.request()
      .input('AssignmentID', sql.Int, assignmentId)
      .input('ReviewerID', sql.Int, req.user.UserID)
      .query(`
        SELECT
          ra.*,
          m.Title AS ManuscriptTitle,
          p.AssignedEditorID
        FROM ReviewAssignments ra
        INNER JOIN Manuscripts m ON ra.ManuscriptID = m.ManuscriptID
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE ra.AssignmentID = @AssignmentID
          AND ra.ReviewerID = @ReviewerID
      `);

    const assignment = checkRes.recordset[0];
    if (!assignment) {
      return res.status(404).json({
        message: 'Assignment not found.',
      });
    }

    if (assignment.AssignmentStatus !== 'Pending') {
      return res.status(409).json({
        message: 'Only pending assignments can be accepted.',
      });
    }

    const transaction = new sql.Transaction(pool);
    await transaction.begin();

    try {
      const updateRes = await new sql.Request(transaction)
        .input('AssignmentID', sql.Int, assignmentId)
        .query(`
          UPDATE ReviewAssignments
          SET AssignmentStatus = 'Accepted'
          OUTPUT INSERTED.*
          WHERE AssignmentID = @AssignmentID
        `);

      const updatedRow = updateRes.recordset[0];

      if (assignment.AssignedEditorID) {
        await new sql.Request(transaction)
          .input('UserID', sql.Int, assignment.AssignedEditorID)
          .input('Title', sql.NVarChar, 'Reviewer Accepted Assignment')
          .input(
            'Message',
            sql.NVarChar,
            `A reviewer has accepted the review assignment for "${assignment.ManuscriptTitle}".`
          )
          .input('RelatedManuscriptID', sql.Int, assignment.ManuscriptID)
          .input('TargetType', sql.NVarChar, 'Assignment')
          .input('TargetID', sql.Int, assignment.AssignmentID)
          .query(`
            INSERT INTO Notifications (UserID, Title, Message, RelatedManuscriptID, TargetType, TargetID)
            VALUES (@UserID, @Title, @Message, @RelatedManuscriptID, @TargetType, @TargetID)
          `);
      }

      await transaction.commit();

      return res.status(200).json({
        message: 'Assignment accepted successfully.',
        assignment: {
          ...updatedRow,
          AllowedDocuments: parseAllowedDocs(updatedRow.AllowedDocuments),
        },
      });
    } catch (txErr) {
      await transaction.rollback();
      throw txErr;
    }
  } catch (error) {
    console.error('Accept assignment error:', error);
    return res.status(500).json({
      message: 'Failed to accept assignment.',
      error: error.message,
    });
  }
};

// 4. PATCH /api/reviewer/assignments/:id/reject
const rejectAssignment = async (req, res) => {
  try {
    const assignmentId = parseId(req.params.id);
    if (!assignmentId) {
      return res.status(400).json({
        message: 'Invalid assignment ID.',
      });
    }

    const pool = await poolPromise;
    const checkRes = await pool.request()
      .input('AssignmentID', sql.Int, assignmentId)
      .input('ReviewerID', sql.Int, req.user.UserID)
      .query(`
        SELECT
          ra.*,
          m.Title AS ManuscriptTitle,
          p.AssignedEditorID
        FROM ReviewAssignments ra
        INNER JOIN Manuscripts m ON ra.ManuscriptID = m.ManuscriptID
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE ra.AssignmentID = @AssignmentID
          AND ra.ReviewerID = @ReviewerID
      `);

    const assignment = checkRes.recordset[0];
    if (!assignment) {
      return res.status(404).json({
        message: 'Assignment not found.',
      });
    }

    if (assignment.AssignmentStatus !== 'Pending') {
      return res.status(409).json({
        message: 'Only pending assignments can be rejected.',
      });
    }

    const transaction = new sql.Transaction(pool);
    await transaction.begin();

    try {
      const updateRes = await new sql.Request(transaction)
        .input('AssignmentID', sql.Int, assignmentId)
        .query(`
          UPDATE ReviewAssignments
          SET AssignmentStatus = 'Rejected'
          OUTPUT INSERTED.*
          WHERE AssignmentID = @AssignmentID
        `);

      const updatedRow = updateRes.recordset[0];

      if (assignment.AssignedEditorID) {
        await new sql.Request(transaction)
          .input('UserID', sql.Int, assignment.AssignedEditorID)
          .input('Title', sql.NVarChar, 'Reviewer Rejected Assignment')
          .input(
            'Message',
            sql.NVarChar,
            `A reviewer has rejected the review assignment for "${assignment.ManuscriptTitle}". You may need to assign another reviewer.`
          )
          .input('RelatedManuscriptID', sql.Int, assignment.ManuscriptID)
          .input('TargetType', sql.NVarChar, 'Assignment')
          .input('TargetID', sql.Int, assignment.AssignmentID)
          .query(`
            INSERT INTO Notifications (UserID, Title, Message, RelatedManuscriptID, TargetType, TargetID)
            VALUES (@UserID, @Title, @Message, @RelatedManuscriptID, @TargetType, @TargetID)
          `);
      }

      await transaction.commit();

      return res.status(200).json({
        message: 'Assignment rejected successfully.',
        assignment: {
          ...updatedRow,
          AllowedDocuments: parseAllowedDocs(updatedRow.AllowedDocuments),
        },
      });
    } catch (txErr) {
      await transaction.rollback();
      throw txErr;
    }
  } catch (error) {
    console.error('Reject assignment error:', error);
    return res.status(500).json({
      message: 'Failed to reject assignment.',
      error: error.message,
    });
  }
};

// 5. GET /api/reviewer/assignments/:id/file
const downloadAssignedManuscript = async (req, res) => {
  try {
    const assignmentId = parseId(req.params.id);
    const reviewerId = req.user.UserID;

    if (!assignmentId) {
      return res.status(400).json({
        message: 'Invalid assignment ID.',
      });
    }

    const pool = await poolPromise;
    const assignRes = await pool.request()
      .input('AssignmentID', sql.Int, assignmentId)
      .input('ReviewerID', sql.Int, reviewerId)
      .query(`
        SELECT AssignmentID, ManuscriptID, VersionNumber, ReviewerID, AssignmentStatus, AllowedDocuments
        FROM ReviewAssignments
        WHERE AssignmentID = @AssignmentID
          AND ReviewerID = @ReviewerID
      `);

    const assignment = assignRes.recordset[0];
    if (!assignment) {
      return res.status(404).json({
        message: 'Review assignment not found.',
      });
    }

    if (!['Accepted', 'Completed'].includes(assignment.AssignmentStatus)) {
      return res.status(403).json({
        message: 'Accept the assignment before downloading files.',
      });
    }

    // Support explicit ?fileType=original|manuscript|response AND legacy Flutter calls omitting ?fileType
    const rawFileType = req.query.fileType ? String(req.query.fileType).trim() : null;
    const fileType = rawFileType || (assignment.VersionNumber === 1 ? 'original' : 'manuscript');

    if (!['original', 'manuscript', 'response'].includes(fileType)) {
      return res.status(400).json({
        message: 'Invalid file type.',
      });
    }

    const documentTypeMap = {
      original: 'Original',
      manuscript: 'Revised',
      response: 'Response',
    };

    const allowedDocs = parseAllowedDocs(assignment.AllowedDocuments);
    const requiredDocument = documentTypeMap[fileType];

    if (!allowedDocs.includes(requiredDocument)) {
      return res.status(403).json({
        message: 'You are not allowed to download this document.',
      });
    }

    const versionNumber = fileType === 'original' ? 1 : assignment.VersionNumber;

    const verRes = await pool.request()
      .input('ManuscriptID', sql.Int, assignment.ManuscriptID)
      .input('VersionNumber', sql.Int, versionNumber)
      .query(`
        SELECT VersionID, FilePath, OriginalFilePath, ResponseFilePath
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

    let relativeFilePath;
    if (fileType === 'original') {
      relativeFilePath = version.OriginalFilePath || version.FilePath;
    } else if (fileType === 'manuscript') {
      relativeFilePath = version.FilePath;
    } else {
      relativeFilePath = version.ResponseFilePath;
    }

    if (!relativeFilePath) {
      return res.status(404).json({
        message: 'This file is not available for this version.',
      });
    }

    const cleanRelative = relativeFilePath.replace(/^\/+/, '');
    const uploadDirectory = path.resolve(process.cwd(), 'uploads', 'manuscripts');

    // Support both 'uploads/manuscripts/file.pdf' and 'file.pdf'
    const candidates = path.isAbsolute(cleanRelative)
      ? [path.resolve(cleanRelative)]
      : [
          path.resolve(process.cwd(), cleanRelative),
          path.resolve(uploadDirectory, cleanRelative),
        ];

    let filePath = null;
    for (const candidate of [...new Set(candidates)]) {
      const relativeToUploads = path.relative(uploadDirectory, candidate);
      const isInsideUploads =
        relativeToUploads !== '' &&
        !relativeToUploads.startsWith('..') &&
        !path.isAbsolute(relativeToUploads);

      if (!isInsideUploads) {
        continue;
      }

      try {
        await fs.access(candidate);
        filePath = candidate;
        break;
      } catch (err) {
        if (err.code !== 'ENOENT') {
          throw err;
        }
      }
    }

    if (!filePath) {
      console.error('Reviewer file not found:', {
        storedPath: relativeFilePath,
        uploadDirectory,
        candidates,
      });
      return res.status(404).json({
        message: 'The requested file could not be found.',
      });
    }

    return res.download(filePath, path.basename(filePath));
  } catch (error) {
    console.error('Reviewer download error:', error);
    return res.status(500).json({
      message: 'Unable to download manuscript file.',
      error: error.message,
    });
  }
};

// 6. POST /api/reviewer/assignments/:id/review
const submitReview = async (req, res) => {
  try {
    const assignmentId = parseId(req.params.id);
    if (!assignmentId) {
      return res.status(400).json({
        message: 'Invalid assignment ID.',
      });
    }

    const {
      Score,
      CommentsForAuthor,
      ConfidentialCommentsForEditor,
      Recommendation,
    } = req.body;

    const score = Number(Score);
    if (!Number.isInteger(score) || score < 1 || score > 10) {
      return res.status(400).json({
        message: 'Score must be an integer between 1 and 10.',
      });
    }

    if (typeof CommentsForAuthor !== 'string' || !CommentsForAuthor.trim()) {
      return res.status(400).json({
        message: 'CommentsForAuthor are required.',
      });
    }

    if (
      typeof ConfidentialCommentsForEditor !== 'string' ||
      !ConfidentialCommentsForEditor.trim()
    ) {
      return res.status(400).json({
        message: 'ConfidentialCommentsForEditor are required.',
      });
    }

    const allowedRecommendations = ['Accept', 'MinorRevision', 'MajorRevision', 'Reject'];
    if (!allowedRecommendations.includes(Recommendation)) {
      return res.status(400).json({
        message: 'Invalid recommendation.',
      });
    }

    const pool = await poolPromise;
    const assignRes = await pool.request()
      .input('AssignmentID', sql.Int, assignmentId)
      .input('ReviewerID', sql.Int, req.user.UserID)
      .query(`
        SELECT
          ra.*,
          m.Title AS ManuscriptTitle,
          p.AssignedEditorID
        FROM ReviewAssignments ra
        INNER JOIN Manuscripts m ON ra.ManuscriptID = m.ManuscriptID
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE ra.AssignmentID = @AssignmentID
          AND ra.ReviewerID = @ReviewerID
      `);

    const assignment = assignRes.recordset[0];
    if (!assignment) {
      return res.status(404).json({
        message: 'Assignment not found.',
      });
    }

    if (assignment.AssignmentStatus !== 'Accepted') {
      return res.status(409).json({
        message: 'You must accept the assignment before submitting a review.',
      });
    }

    const existingReviewRes = await pool.request()
      .input('AssignmentID', sql.Int, assignmentId)
      .query('SELECT ReviewID FROM Reviews WHERE AssignmentID = @AssignmentID');

    if (existingReviewRes.recordset.length > 0) {
      return res.status(409).json({
        message: 'A review has already been submitted for this assignment.',
      });
    }

    const transaction = new sql.Transaction(pool);
    await transaction.begin();

    try {
      const insertReviewRes = await new sql.Request(transaction)
        .input('AssignmentID', sql.Int, assignmentId)
        .input('Score', sql.Int, score)
        .input('CommentsForAuthor', sql.NVarChar, CommentsForAuthor.trim())
        .input('ConfidentialCommentsForEditor', sql.NVarChar, ConfidentialCommentsForEditor.trim())
        .input('Recommendation', sql.NVarChar, Recommendation)
        .query(`
          INSERT INTO Reviews (AssignmentID, Score, CommentsForAuthor, ConfidentialCommentsForEditor, Recommendation)
          OUTPUT INSERTED.*
          VALUES (@AssignmentID, @Score, @CommentsForAuthor, @ConfidentialCommentsForEditor, @Recommendation)
        `);

      const createdReview = insertReviewRes.recordset[0];

      await new sql.Request(transaction)
        .input('AssignmentID', sql.Int, assignmentId)
        .query(`
          UPDATE ReviewAssignments
          SET AssignmentStatus = 'Completed'
          WHERE AssignmentID = @AssignmentID
        `);

      if (assignment.AssignedEditorID) {
        await new sql.Request(transaction)
          .input('UserID', sql.Int, assignment.AssignedEditorID)
          .input('Title', sql.NVarChar, 'Review Submitted')
          .input(
            'Message',
            sql.NVarChar,
            `A reviewer has submitted their review for "${assignment.ManuscriptTitle}".`
          )
          .input('RelatedManuscriptID', sql.Int, assignment.ManuscriptID)
          .input('TargetType', sql.NVarChar, 'Assignment')
          .input('TargetID', sql.Int, assignment.AssignmentID)
          .query(`
            INSERT INTO Notifications (UserID, Title, Message, RelatedManuscriptID, TargetType, TargetID)
            VALUES (@UserID, @Title, @Message, @RelatedManuscriptID, @TargetType, @TargetID)
          `);
      }

      await transaction.commit();

      return res.status(201).json({
        message: 'Review submitted successfully.',
        review: createdReview,
      });
    } catch (txErr) {
      await transaction.rollback();
      throw txErr;
    }
  } catch (error) {
    console.error('Submit review error:', error);
    return res.status(500).json({
      message: 'Failed to submit review.',
      error: error.message,
    });
  }
};

module.exports = {
  getMyAssignments,
  getAssignmentById,
  acceptAssignment,
  rejectAssignment,
  downloadAssignedManuscript,
  submitReview,
};