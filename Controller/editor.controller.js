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

// Reusable helper: Verify Editor owns/manages this publication
const EDITOR_PUB_CONDITION = `
  (
    p.AssignedEditorID = @EditorID
    OR EXISTS (
      SELECT 1 FROM PublicationStaff ps
      WHERE ps.PublicationID = p.PublicationID
        AND ps.UserID = @EditorID
        AND ps.AssignedRole = 'Editor'
    )
  )
`;

// 1. GET /api/editor/publications
const getEditorPublications = async (req, res) => {
  try {
    const pool = await poolPromise;
    const result = await pool.request()
      .input('EditorID', sql.Int, req.user.UserID)
      .query(`
        SELECT p.*,
               (SELECT COUNT(*) FROM Manuscripts m WHERE m.PublicationID = p.PublicationID) AS ManuscriptCount
        FROM Publications p
        WHERE ${EDITOR_PUB_CONDITION}
        ORDER BY p.CreatedAt DESC, p.PublicationID DESC
      `);

    const publications = result.recordset.map((p) => ({
      ...p,
      _count: {
        Manuscripts: p.ManuscriptCount || 0,
      },
    }));

    return res.status(200).json({
      count: publications.length,
      publications,
    });
  } catch (error) {
    console.error('Get editor publications error:', error);
    return res.status(500).json({
      message: 'Failed to fetch assigned publications.',
      error: error.message,
    });
  }
};

// 2. GET /api/editor/manuscripts
const getEditorManuscripts = async (req, res) => {
  try {
    const pool = await poolPromise;
    const editorId = req.user.UserID;

    const msRes = await pool.request()
      .input('EditorID', sql.Int, editorId)
      .query(`
        SELECT
          m.ManuscriptID,
          m.PublicationID,
          m.MainAuthorID,
          m.Title,
          m.Abstract,
          m.Keywords,
          m.CurrentVersion,
          m.CurrentStatus,
          m.SubmittedDate,
          p.Title AS PubTitle,
          p.Type AS PubType,
          p.ResearchDomain AS PubDomain,
          u.UserID AS AuthorID,
          u.FullName AS AuthorName,
          u.Email AS AuthorEmail,
          u.Affiliation AS AuthorAffiliation
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        INNER JOIN Users u ON m.MainAuthorID = u.UserID
        WHERE ${EDITOR_PUB_CONDITION}
        ORDER BY m.SubmittedDate DESC
      `);

    const coRes = await pool.request()
      .input('EditorID', sql.Int, editorId)
      .query(`
        SELECT ca.*
        FROM ManuscriptCoAuthors ca
        INNER JOIN Manuscripts m ON ca.ManuscriptID = m.ManuscriptID
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE ${EDITOR_PUB_CONDITION}
        ORDER BY ca.AuthorOrder ASC
      `);

    const verRes = await pool.request()
      .input('EditorID', sql.Int, editorId)
      .query(`
        SELECT mv.VersionID, mv.ManuscriptID, mv.VersionNumber, mv.UploadedAt, mv.AuthorResponseNote
        FROM ManuscriptVersions mv
        INNER JOIN Manuscripts m ON mv.ManuscriptID = m.ManuscriptID
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE ${EDITOR_PUB_CONDITION}
        ORDER BY mv.VersionNumber DESC
      `);

    const assignRes = await pool.request()
      .input('EditorID', sql.Int, editorId)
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
          revUser.FullName AS ReviewerName,
          revUser.Email AS ReviewerEmail,
          r.ReviewID,
          r.Score,
          r.CommentsForAuthor,
          r.ConfidentialCommentsForEditor,
          r.Recommendation,
          r.SubmittedDate
        FROM ReviewAssignments ra
        INNER JOIN Manuscripts m ON ra.ManuscriptID = m.ManuscriptID
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        INNER JOIN Users revUser ON ra.ReviewerID = revUser.UserID
        LEFT JOIN Reviews r ON ra.AssignmentID = r.AssignmentID
        WHERE ${EDITOR_PUB_CONDITION}
        ORDER BY ra.AssignedDate ASC
      `);

    const manuscripts = msRes.recordset.map((m) => {
      const mCoAuthors = coRes.recordset.filter((c) => c.ManuscriptID === m.ManuscriptID);
      const mVersions = verRes.recordset.filter((v) => v.ManuscriptID === m.ManuscriptID);
      const mAssignments = assignRes.recordset
        .filter((a) => a.ManuscriptID === m.ManuscriptID)
        .map((a) => ({
          AssignmentID: a.AssignmentID,
          ManuscriptID: a.ManuscriptID,
          VersionNumber: a.VersionNumber,
          ReviewerID: a.ReviewerID,
          DueDate: a.DueDate,
          Status: a.AssignmentStatus,
          AssignmentStatus: a.AssignmentStatus,
          AssignedDate: a.AssignedDate,
          AllowedDocuments: parseAllowedDocs(a.AllowedDocuments),
          Reviewer: {
            UserID: a.ReviewerID,
            FullName: a.ReviewerName,
            Email: a.ReviewerEmail,
          },
          Reviews: a.ReviewID
            ? [
                {
                  ReviewID: a.ReviewID,
                  AssignmentID: a.AssignmentID,
                  Score: a.Score,
                  CommentsForAuthor: a.CommentsForAuthor,
                  ConfidentialCommentsForEditor: a.ConfidentialCommentsForEditor,
                  Recommendation: a.Recommendation,
                  SubmittedDate: a.SubmittedDate,
                },
              ]
            : [],
        }));

      return {
        ManuscriptID: m.ManuscriptID,
        PublicationID: m.PublicationID,
        MainAuthorID: m.MainAuthorID,
        Title: m.Title,
        Abstract: m.Abstract,
        Keywords: m.Keywords,
        CurrentVersion: m.CurrentVersion,
        CurrentStatus: m.CurrentStatus,
        SubmittedDate: m.SubmittedDate,
        AuthorName: m.AuthorName,
        AuthorEmail: m.AuthorEmail,
        AuthorAffiliation: m.AuthorAffiliation,
        PublicationTitle: m.PubTitle,
        PublicationType: m.PubType,
        ResearchDomain: m.PubDomain,
        Publication: {
          PublicationID: m.PublicationID,
          Title: m.PubTitle,
          Type: m.PubType,
          ResearchDomain: m.PubDomain,
        },
        MainAuthor: {
          UserID: m.AuthorID,
          FullName: m.AuthorName,
          Email: m.AuthorEmail,
          Affiliation: m.AuthorAffiliation,
        },
        ManuscriptCoAuthors: mCoAuthors,
        ManuscriptVersions: mVersions,
        ReviewAssignments: mAssignments,
      };
    });

    return res.status(200).json({
      count: manuscripts.length,
      manuscripts,
    });
  } catch (error) {
    console.error('Get editor manuscripts error:', error);
    return res.status(500).json({
      message: 'Failed to fetch manuscripts.',
      error: error.message,
    });
  }
};

// 3. GET /api/editor/manuscripts/:id
const getEditorManuscriptById = async (req, res) => {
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
      .input('EditorID', sql.Int, req.user.UserID)
      .query(`
        SELECT
          m.ManuscriptID,
          m.PublicationID,
          m.MainAuthorID,
          m.Title,
          m.Abstract,
          m.Keywords,
          m.CurrentVersion,
          m.CurrentStatus,
          m.SubmittedDate,
          p.Title AS PubTitle,
          p.Type AS PubType,
          p.ISSN_or_Code AS PubISSN,
          p.ResearchDomain AS PubDomain,
          p.ConferenceDeadline AS PubDeadline,
          p.Status AS PubStatus,
          u.UserID AS AuthorID,
          u.FullName AS AuthorName,
          u.Email AS AuthorEmail,
          u.Affiliation AS AuthorAffiliation,
          u.ResearchDomain AS AuthorDomain
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        INNER JOIN Users u ON m.MainAuthorID = u.UserID
        WHERE m.ManuscriptID = @ManuscriptID
          AND ${EDITOR_PUB_CONDITION}
      `);

    const row = msRes.recordset[0];
    if (!row) {
      return res.status(404).json({
        message: 'Manuscript not found in your assigned publications.',
      });
    }

    const [coRes, verRes, histRes, assignRes] = await Promise.all([
      pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query('SELECT * FROM ManuscriptCoAuthors WHERE ManuscriptID = @ManuscriptID ORDER BY AuthorOrder ASC'),
      pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query(`
          SELECT VersionID, ManuscriptID, VersionNumber, UploadedAt, AuthorResponseNote, ResponseFilePath, HighlightedFilePath
          FROM ManuscriptVersions
          WHERE ManuscriptID = @ManuscriptID
          ORDER BY VersionNumber DESC
        `),
      pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query(`
          SELECT h.*, u.FullName AS UpdatedByName, u.Role AS UpdatedByRole
          FROM ManuscriptHistory h
          LEFT JOIN Users u ON h.UpdatedBy = u.UserID
          WHERE h.ManuscriptID = @ManuscriptID
          ORDER BY h.Timestamp DESC
        `),
      pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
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
            u.FullName AS ReviewerName,
            u.Email AS ReviewerEmail,
            u.ResearchDomain AS ExpertiseDomain,
            r.ReviewID,
            r.Score,
            r.CommentsForAuthor,
            r.ConfidentialCommentsForEditor,
            r.Recommendation,
            r.SubmittedDate AS ReviewSubmittedDate
          FROM ReviewAssignments ra
          INNER JOIN Users u ON ra.ReviewerID = u.UserID
          LEFT JOIN Reviews r ON ra.AssignmentID = r.AssignmentID
          WHERE ra.ManuscriptID = @ManuscriptID
          ORDER BY ra.AssignedDate ASC
        `),
    ]);

    let commentResponses = [];
    try {
      const respRes = await pool.request()
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query('SELECT * FROM RevisionCommentResponses WHERE ManuscriptID = @ManuscriptID ORDER BY VersionNumber DESC, ResponseID ASC');
      commentResponses = respRes.recordset;
    } catch {
      commentResponses = [];
    }

    const safeVersions = verRes.recordset.map(({ ResponseFilePath, ...version }) => ({
      ...version,
      HasResponseFile: Boolean(ResponseFilePath),
    }));

    const flatReviews = [];
    const formattedAssignments = assignRes.recordset.map((r) => {
      if (r.ReviewID) {
        flatReviews.push({
          ReviewID: r.ReviewID,
          AssignmentID: r.AssignmentID,
          VersionNumber: r.VersionNumber,
          ReviewerID: r.ReviewerID,
          ReviewerName: r.ReviewerName,
          ReviewerEmail: r.ReviewerEmail,
          Score: r.Score,
          CommentsForAuthor: r.CommentsForAuthor,
          ConfidentialComments: r.ConfidentialCommentsForEditor,
          ConfidentialCommentsForEditor: r.ConfidentialCommentsForEditor,
          Recommendation: r.Recommendation,
          SubmittedDate: r.ReviewSubmittedDate,
        });
      }

      return {
        AssignmentID: r.AssignmentID,
        ManuscriptID: r.ManuscriptID,
        VersionNumber: r.VersionNumber,
        ReviewerID: r.ReviewerID,
        ReviewerName: r.ReviewerName,
        ReviewerEmail: r.ReviewerEmail,
        ExpertiseDomain: r.ExpertiseDomain,
        DueDate: r.DueDate,
        Status: r.AssignmentStatus,
        AssignmentStatus: r.AssignmentStatus,
        AssignedDate: r.AssignedDate,
        AllowedDocuments: parseAllowedDocs(r.AllowedDocuments),
        Reviewer: {
          UserID: r.ReviewerID,
          FullName: r.ReviewerName,
          Email: r.ReviewerEmail,
        },
        Reviews: r.ReviewID
          ? [
              {
                ReviewID: r.ReviewID,
                AssignmentID: r.AssignmentID,
                Score: r.Score,
                CommentsForAuthor: r.CommentsForAuthor,
                ConfidentialCommentsForEditor: r.ConfidentialCommentsForEditor,
                Recommendation: r.Recommendation,
                SubmittedDate: r.ReviewSubmittedDate,
              },
            ]
          : [],
      };
    });

    const manuscript = {
      ManuscriptID: row.ManuscriptID,
      PublicationID: row.PublicationID,
      MainAuthorID: row.MainAuthorID,
      Title: row.Title,
      Abstract: row.Abstract,
      Keywords: row.Keywords,
      CurrentVersion: row.CurrentVersion,
      CurrentStatus: row.CurrentStatus,
      SubmittedDate: row.SubmittedDate,
      AuthorName: row.AuthorName,
      AuthorEmail: row.AuthorEmail,
      AuthorAffiliation: row.AuthorAffiliation,
      PublicationTitle: row.PubTitle,
      PublicationType: row.PubType,
      ResearchDomain: row.PubDomain,
      Publication: {
        PublicationID: row.PublicationID,
        Title: row.PubTitle,
        Type: row.PubType,
        ISSN_or_Code: row.PubISSN,
        ResearchDomain: row.PubDomain,
        ConferenceDeadline: row.PubDeadline,
        Status: row.PubStatus,
      },
      MainAuthor: {
        UserID: row.AuthorID,
        FullName: row.AuthorName,
        Email: row.AuthorEmail,
        Affiliation: row.AuthorAffiliation,
        ResearchDomain: row.AuthorDomain,
      },
      ManuscriptCoAuthors: coRes.recordset,
      ManuscriptVersions: safeVersions,
      ManuscriptHistory: histRes.recordset,
      RevisionCommentResponses: commentResponses,
      ReviewAssignments: formattedAssignments,
      ReviewerAssignments: formattedAssignments,
      Assignments: formattedAssignments,
      Reviews: flatReviews,
    };

    return res.status(200).json({ manuscript });
  } catch (error) {
    console.error('Get editor manuscript error:', error);
    return res.status(500).json({
      message: 'Failed to fetch manuscript details.',
      error: error.message,
    });
  }
};

// 4. GET /api/editor/reviewers?manuscriptId=1
const getMatchingReviewers = async (req, res) => {
  try {
    const manuscriptId = parseId(req.query.manuscriptId);
    if (!manuscriptId) {
      return res.status(400).json({
        message: 'A valid manuscriptId query parameter is required.',
      });
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('EditorID', sql.Int, req.user.UserID)
      .query(`
        SELECT m.ManuscriptID, m.Title, m.Keywords, p.ResearchDomain
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE m.ManuscriptID = @ManuscriptID
          AND ${EDITOR_PUB_CONDITION}
      `);

    const manuscript = msRes.recordset[0];
    if (!manuscript) {
      return res.status(404).json({
        message: 'Manuscript not found in your assigned publications.',
      });
    }

    const revRes = await pool.request().query(`
      SELECT UserID, FullName, Email, Affiliation, ResearchDomain, Specialization
      FROM Users
      WHERE Role = 'Reviewer'
        AND IsApproved = 1
        AND (AccountStatus = 'Active' OR AccountStatus IS NULL)
      ORDER BY FullName ASC
    `);

    const manuscriptDomain = manuscript.ResearchDomain || '';
    const searchText = [manuscript.Title || '', manuscript.Keywords || '', manuscriptDomain]
      .join(' ')
      .toLowerCase();

    const rankedReviewers = revRes.recordset
      .map((reviewer) => {
        const reviewerDomain = (reviewer.ResearchDomain || '').toLowerCase().trim();
        const manuscriptDomainLower = manuscriptDomain.toLowerCase().trim();
        const domainMatch = reviewerDomain !== '' && reviewerDomain === manuscriptDomainLower;

        const specialization = (reviewer.Specialization || '').toLowerCase();
        const terms = specialization
          .split(/[,;|]/)
          .map((term) => term.trim())
          .filter(Boolean);

        const matchingTerms = terms.filter((term) => searchText.includes(term));

        return {
          ...reviewer,
          ExpertiseDomain: reviewer.ResearchDomain || reviewer.Specialization || 'General',
          domainMatch,
          specializationMatch: matchingTerms.length > 0,
          matchingTerms,
        };
      })
      .sort((a, b) => {
        if (a.domainMatch !== b.domainMatch) {
          return Number(b.domainMatch) - Number(a.domainMatch);
        }
        if (a.specializationMatch !== b.specializationMatch) {
          return Number(b.specializationMatch) - Number(a.specializationMatch);
        }
        return a.FullName.localeCompare(b.FullName);
      });

    return res.status(200).json({
      count: rankedReviewers.length,
      manuscriptId,
      researchDomain: manuscriptDomain,
      reviewers: rankedReviewers,
    });
  } catch (error) {
    console.error('Get matching reviewers error:', error);
    return res.status(500).json({
      message: 'Failed to fetch reviewers.',
      error: error.message,
    });
  }
};

// 5. GET /api/editor/manuscripts/:id/versions/:versionNumber/file
const downloadEditorManuscript = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    const versionNumber = parseId(req.params.versionNumber);
    // Default to 'manuscript' if older Flutter client omits ?fileType
    const fileType = req.query.fileType ? String(req.query.fileType).trim() : 'manuscript';

    if (!manuscriptId || !versionNumber) {
      return res.status(400).json({
        message: 'Invalid manuscript ID or version number.',
      });
    }

    if (!['original', 'manuscript', 'response'].includes(fileType)) {
      return res.status(400).json({
        message: 'fileType must be original, manuscript, or response.',
      });
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('EditorID', sql.Int, req.user.UserID)
      .query(`
        SELECT m.ManuscriptID
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE m.ManuscriptID = @ManuscriptID
          AND ${EDITOR_PUB_CONDITION}
      `);

    if (msRes.recordset.length === 0) {
      return res.status(404).json({
        message: 'Manuscript not found in your assigned publications.',
      });
    }

    const verRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, versionNumber)
      .query(`
        SELECT VersionNumber, FilePath, OriginalFilePath, ResponseFilePath
        FROM ManuscriptVersions
        WHERE ManuscriptID = @ManuscriptID AND VersionNumber = @VersionNumber
      `);

    const version = verRes.recordset[0];
    if (!version) {
      return res.status(404).json({
        message: 'Manuscript version not found.',
      });
    }

    let relativeFilePath;

    if (fileType === 'original') {
      if (version.OriginalFilePath) {
        relativeFilePath = version.OriginalFilePath;
      } else {
        const v1Res = await pool.request()
          .input('ManuscriptID', sql.Int, manuscriptId)
          .query('SELECT FilePath FROM ManuscriptVersions WHERE ManuscriptID = @ManuscriptID AND VersionNumber = 1');
        relativeFilePath = v1Res.recordset[0]?.FilePath;
      }
    } else if (fileType === 'manuscript') {
      relativeFilePath = version.FilePath;
    } else {
      relativeFilePath = version.ResponseFilePath;
    }

    if (!relativeFilePath) {
      return res.status(404).json({
        message: 'The requested document is not available.',
      });
    }

    const cleanRelative = relativeFilePath.replace(/^\/+/, '');
    const uploadDirectory = path.resolve(process.cwd(), 'uploads', 'manuscripts');
    const absoluteFilePath = path.resolve(process.cwd(), cleanRelative);

    if (!absoluteFilePath.startsWith(uploadDirectory + path.sep)) {
      return res.status(403).json({
        message: 'Invalid manuscript file path.',
      });
    }

    await fs.access(absoluteFilePath);
    return res.download(absoluteFilePath, path.basename(absoluteFilePath));
  } catch (error) {
    if (error.code === 'ENOENT') {
      return res.status(404).json({
        message: 'Requested document was not found on the server.',
      });
    }
    console.error('Download editor document error:', error);
    return res.status(500).json({
      message: 'Failed to download document.',
      error: error.message,
    });
  }
};

// 6. POST /api/editor/manuscripts/:id/assign-reviewers
const assignReviewers = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    const rawReviewerIDs = req.body.ReviewerIDs ?? req.body.reviewerIds;
    const rawDueDate = req.body.DueDate ?? req.body.dueDate;
    const rawAllowedDocs = req.body.AllowedDocuments ?? req.body.allowedDocuments;

    if (!manuscriptId) {
      return res.status(400).json({
        message: 'Invalid manuscript ID.',
      });
    }

    // Minimum 1, Maximum 2 reviewers
    if (!Array.isArray(rawReviewerIDs) || rawReviewerIDs.length < 1 || rawReviewerIDs.length > 2) {
      return res.status(400).json({
        message: 'You must assign at least 1 and at most 2 reviewers.',
      });
    }

    const reviewerIds = rawReviewerIDs.map(Number);
    if (reviewerIds.some((id) => !Number.isInteger(id) || id <= 0)) {
      return res.status(400).json({
        message: 'Reviewer IDs must be valid positive integers.',
      });
    }

    if (new Set(reviewerIds).size !== reviewerIds.length) {
      return res.status(400).json({
        message: 'Duplicate reviewers are not allowed.',
      });
    }

    const validDocumentTypes = ['Original', 'Revised', 'Response'];
    // Default to ['Original'] if omitted by legacy Flutter call
    const allowedDocuments = Array.isArray(rawAllowedDocs) ? rawAllowedDocs : ['Original'];

    if (
      allowedDocuments.length === 0 ||
      allowedDocuments.some((doc) => !validDocumentTypes.includes(doc)) ||
      new Set(allowedDocuments).size !== allowedDocuments.length
    ) {
      return res.status(400).json({
        message: 'Select at least one valid document (Original, Revised, Response) for reviewers.',
      });
    }

    let dueDate = null;
    if (rawDueDate !== undefined && rawDueDate !== null && rawDueDate !== '') {
      dueDate = new Date(rawDueDate);
      if (Number.isNaN(dueDate.getTime())) {
        return res.status(400).json({
          message: 'DueDate must be a valid date.',
        });
      }
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('EditorID', sql.Int, req.user.UserID)
      .query(`
        SELECT m.ManuscriptID, m.Title, m.CurrentVersion, m.CurrentStatus
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE m.ManuscriptID = @ManuscriptID
          AND ${EDITOR_PUB_CONDITION}
      `);

    const manuscript = msRes.recordset[0];
    if (!manuscript) {
      return res.status(404).json({
        message: 'Manuscript not found in your assigned publications.',
      });
    }

    const currentVersion = manuscript.CurrentVersion || 1;
    const assignableStatuses = ['Submitted', 'DeskAccepted', 'RevisionRequired', 'RevisionSubmitted'];
    if (!assignableStatuses.includes(manuscript.CurrentStatus)) {
      return res.status(409).json({
        message: 'This manuscript is not ready for reviewer assignment.',
      });
    }

    const verRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, currentVersion)
      .query(`
        SELECT VersionNumber, FilePath, ResponseFilePath
        FROM ManuscriptVersions
        WHERE ManuscriptID = @ManuscriptID AND VersionNumber = @VersionNumber
      `);

    const version = verRes.recordset[0];
    if (!version) {
      return res.status(404).json({
        message: 'Current manuscript version was not found.',
      });
    }

    const availableDocuments =
      currentVersion === 1
        ? ['Original']
        : ['Original', 'Revised', ...(version.ResponseFilePath ? ['Response'] : [])];

    const unavailableDocuments = allowedDocuments.filter((doc) => !availableDocuments.includes(doc));
    if (unavailableDocuments.length > 0) {
      return res.status(400).json({
        message: `These documents are not available for Version ${currentVersion}: ${unavailableDocuments.join(', ')}.`,
        availableDocuments,
      });
    }

    if (!version.FilePath) {
      return res.status(404).json({
        message: 'The manuscript file is missing.',
      });
    }

    // Confirm all selected users are approved & active Reviewers
    const validReviewers = [];
    for (const rId of reviewerIds) {
      const rRes = await pool.request()
        .input('UserID', sql.Int, rId)
        .query(`
          SELECT UserID, FullName, Email
          FROM Users
          WHERE UserID = @UserID
            AND Role = 'Reviewer'
            AND IsApproved = 1
            AND (AccountStatus = 'Active' OR AccountStatus IS NULL)
        `);
      if (rRes.recordset[0]) {
        validReviewers.push(rRes.recordset[0]);
      }
    }

    if (validReviewers.length !== reviewerIds.length) {
      return res.status(400).json({
        message: 'All selected users must be approved Reviewers.',
      });
    }

    // Prevent duplicate assignments for this version
    const existingRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, currentVersion)
      .query(`
        SELECT COUNT(*) AS cnt
        FROM ReviewAssignments
        WHERE ManuscriptID = @ManuscriptID AND VersionNumber = @VersionNumber
      `);

    if (existingRes.recordset[0].cnt > 0) {
      return res.status(409).json({
        message: 'Reviewers have already been assigned to this manuscript version.',
      });
    }

    const allowedDocsStr = allowedDocuments.join(',');
    const transaction = new sql.Transaction(pool);
    await transaction.begin();

    try {
      const createdAssignments = [];

      for (const rev of validReviewers) {
        const insAssign = await new sql.Request(transaction)
          .input('ManuscriptID', sql.Int, manuscriptId)
          .input('VersionNumber', sql.Int, currentVersion)
          .input('ReviewerID', sql.Int, rev.UserID)
          .input('DueDate', sql.DateTime, dueDate)
          .input('AllowedDocuments', sql.NVarChar, allowedDocsStr)
          .query(`
            INSERT INTO ReviewAssignments (ManuscriptID, VersionNumber, ReviewerID, DueDate, AssignmentStatus, AllowedDocuments)
            OUTPUT INSERTED.*
            VALUES (@ManuscriptID, @VersionNumber, @ReviewerID, @DueDate, 'Pending', @AllowedDocuments)
          `);

        const row = insAssign.recordset[0];
        const formatted = {
          ...row,
          AllowedDocuments: allowedDocuments,
          Reviewer: {
            UserID: rev.UserID,
            FullName: rev.FullName,
            Email: rev.Email,
          },
        };
        createdAssignments.push(formatted);

        await new sql.Request(transaction)
          .input('UserID', sql.Int, rev.UserID)
          .input('Title', sql.NVarChar, 'New Manuscript Review Assignment')
          .input(
            'Message',
            sql.NVarChar,
            `You have been assigned to review "${manuscript.Title}" (Version ${currentVersion}). Please accept or reject the assignment.`
          )
          .input('RelatedManuscriptID', sql.Int, manuscriptId)
          .input('TargetType', sql.NVarChar, 'Assignment')
          .input('TargetID', sql.Int, row.AssignmentID)
          .query(`
            INSERT INTO Notifications (UserID, Title, Message, RelatedManuscriptID, TargetType, TargetID)
            VALUES (@UserID, @Title, @Message, @RelatedManuscriptID, @TargetType, @TargetID)
          `);
      }

      await new sql.Request(transaction)
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query(`UPDATE Manuscripts SET CurrentStatus = 'UnderReview' WHERE ManuscriptID = @ManuscriptID`);

      await new sql.Request(transaction)
        .input('ManuscriptID', sql.Int, manuscriptId)
        .input('Status', sql.NVarChar, 'UnderReview')
        .input(
          'Remarks',
          sql.NVarChar,
          `${reviewerIds.length} reviewer(s) assigned for Version ${currentVersion}. Documents shared: ${allowedDocuments.join(', ')}.`
        )
        .input('UpdatedBy', sql.Int, req.user.UserID)
        .query(`
          INSERT INTO ManuscriptHistory (ManuscriptID, Status, Remarks, UpdatedBy)
          VALUES (@ManuscriptID, @Status, @Remarks, @UpdatedBy)
        `);

      await transaction.commit();

      return res.status(201).json({
        message: `${createdAssignments.length} reviewer(s) assigned successfully.`,
        manuscriptId,
        versionNumber: currentVersion,
        allowedDocuments,
        assignments: createdAssignments,
      });
    } catch (txErr) {
      await transaction.rollback();
      throw txErr;
    }
  } catch (error) {
    console.error('Assign reviewers error:', error);
    return res.status(500).json({
      message: 'Failed to assign Reviewers.',
      error: error.message,
    });
  }
};

// 7. GET /api/editor/manuscripts/:id/reviews
const getManuscriptReviews = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    if (!manuscriptId) {
      return res.status(400).json({ message: 'Invalid manuscript ID.' });
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('EditorID', sql.Int, req.user.UserID)
      .query(`
        SELECT m.ManuscriptID, m.Title, m.CurrentVersion, m.CurrentStatus
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE m.ManuscriptID = @ManuscriptID
          AND ${EDITOR_PUB_CONDITION}
      `);

    const manuscript = msRes.recordset[0];
    if (!manuscript) {
      return res.status(404).json({ message: 'Manuscript not found.' });
    }

    const currentVersion = manuscript.CurrentVersion || 1;
    const assignRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, currentVersion)
      .query(`
        SELECT
          ra.AssignmentID,
          ra.AssignmentStatus,
          ra.ReviewerID,
          ra.AllowedDocuments,
          u.FullName,
          u.Email,
          u.ResearchDomain,
          u.Specialization,
          r.ReviewID,
          r.Score,
          r.CommentsForAuthor,
          r.ConfidentialCommentsForEditor,
          r.Recommendation,
          r.SubmittedDate
        FROM ReviewAssignments ra
        INNER JOIN Users u ON ra.ReviewerID = u.UserID
        LEFT JOIN Reviews r ON ra.AssignmentID = r.AssignmentID
        WHERE ra.ManuscriptID = @ManuscriptID AND ra.VersionNumber = @VersionNumber
        ORDER BY ra.AssignedDate ASC
      `);

    const reviews = assignRes.recordset.map((row) => ({
      AssignmentID: row.AssignmentID,
      AssignmentStatus: row.AssignmentStatus,
      AllowedDocuments: parseAllowedDocs(row.AllowedDocuments),
      Reviewer: {
        UserID: row.ReviewerID,
        FullName: row.FullName,
        Email: row.Email,
        ResearchDomain: row.ResearchDomain,
        Specialization: row.Specialization,
      },
      review: row.ReviewID
        ? {
            ReviewID: row.ReviewID,
            AssignmentID: row.AssignmentID,
            Score: row.Score,
            CommentsForAuthor: row.CommentsForAuthor,
            ConfidentialCommentsForEditor: row.ConfidentialCommentsForEditor,
            Recommendation: row.Recommendation,
            SubmittedDate: row.SubmittedDate,
          }
        : null,
    }));

    return res.status(200).json({
      manuscript: {
        ManuscriptID: manuscript.ManuscriptID,
        Title: manuscript.Title,
        CurrentVersion: currentVersion,
        CurrentStatus: manuscript.CurrentStatus,
      },
      reviews,
    });
  } catch (error) {
    console.error('Get manuscript reviews error:', error);
    return res.status(500).json({ message: 'Server error.', error: error.message });
  }
};

// 8. PATCH /api/editor/manuscripts/:id/decision
const makeFinalDecision = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    const Decision = req.body.Decision || req.body.decision || req.body.status;
    const Remarks = req.body.Remarks ?? req.body.remarks;

    const allowedDecisions = ['Accepted', 'Rejected', 'RevisionRequired'];

    if (!manuscriptId) {
      return res.status(400).json({ message: 'Invalid manuscript ID.' });
    }

    if (!allowedDecisions.includes(Decision)) {
      return res.status(400).json({
        message: 'Decision must be Accepted, Rejected, or RevisionRequired.',
      });
    }

    if (Remarks !== undefined && Remarks !== null && typeof Remarks !== 'string') {
      return res.status(400).json({ message: 'Remarks must be a string.' });
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('EditorID', sql.Int, req.user.UserID)
      .query(`
        SELECT m.ManuscriptID, m.Title, m.MainAuthorID, m.CurrentStatus
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE m.ManuscriptID = @ManuscriptID
          AND ${EDITOR_PUB_CONDITION}
      `);

    const manuscript = msRes.recordset[0];
    if (!manuscript) {
      return res.status(404).json({ message: 'Manuscript not found.' });
    }

    if (!['UnderReview', 'RevisionSubmitted', 'DeskAccepted'].includes(manuscript.CurrentStatus)) {
      return res.status(409).json({
        message: 'A final decision can only be made for a manuscript under review.',
      });
    }

    const finalRemarks = Remarks?.trim() || null;
    const transaction = new sql.Transaction(pool);
    await transaction.begin();

    try {
      await new sql.Request(transaction)
        .input('ManuscriptID', sql.Int, manuscriptId)
        .input('Decision', sql.NVarChar, Decision)
        .query('UPDATE Manuscripts SET CurrentStatus = @Decision WHERE ManuscriptID = @ManuscriptID');

      await new sql.Request(transaction)
        .input('ManuscriptID', sql.Int, manuscriptId)
        .input('Status', sql.NVarChar, Decision)
        .input('Remarks', sql.NVarChar, finalRemarks)
        .input('UpdatedBy', sql.Int, req.user.UserID)
        .query(`
          INSERT INTO ManuscriptHistory (ManuscriptID, Status, Remarks, UpdatedBy)
          VALUES (@ManuscriptID, @Status, @Remarks, @UpdatedBy)
        `);

      const notifMsg = finalRemarks
        ? `A final decision of ${Decision} has been made for "${manuscript.Title}". Editor remarks: ${finalRemarks}`
        : `A final decision of ${Decision} has been made for "${manuscript.Title}".`;

      await new sql.Request(transaction)
        .input('UserID', sql.Int, manuscript.MainAuthorID)
        .input('Title', sql.NVarChar, `Manuscript ${Decision}`)
        .input('Message', sql.NVarChar, notifMsg)
        .input('RelatedManuscriptID', sql.Int, manuscriptId)
        .input('TargetType', sql.NVarChar, 'Manuscript')
        .input('TargetID', sql.Int, manuscriptId)
        .query(`
          INSERT INTO Notifications (UserID, Title, Message, RelatedManuscriptID, TargetType, TargetID)
          VALUES (@UserID, @Title, @Message, @RelatedManuscriptID, @TargetType, @TargetID)
        `);

      await transaction.commit();

      return res.status(200).json({
        message: 'Final manuscript decision saved successfully.',
        manuscript: {
          ManuscriptID: manuscript.ManuscriptID,
          Title: manuscript.Title,
          CurrentStatus: Decision,
        },
      });
    } catch (txErr) {
      await transaction.rollback();
      throw txErr;
    }
  } catch (error) {
    console.error('Make final decision error:', error);
    return res.status(500).json({ message: 'Server error.', error: error.message });
  }
};

// 9. POST /api/editor/manuscripts/:id/replace-reviewer
const replaceRejectedReviewer = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    const editorId = req.user.UserID;

    const rejectedAssignmentId = parseId(req.body.RejectedAssignmentID ?? req.body.oldAssignmentId);
    const newReviewerId = parseId(req.body.NewReviewerID ?? req.body.newReviewerId);
    const rawDueDate = req.body.DueDate ?? req.body.dueDate;

    if (!manuscriptId || !rejectedAssignmentId || !newReviewerId) {
      return res.status(400).json({
        message: 'Invalid manuscript, assignment, or reviewer ID.',
      });
    }

    let parsedDueDate;
    if (rawDueDate !== undefined && rawDueDate !== null && rawDueDate !== '') {
      parsedDueDate = new Date(rawDueDate);
      if (Number.isNaN(parsedDueDate.getTime())) {
        return res.status(400).json({
          message: 'Invalid due date.',
        });
      }
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('EditorID', sql.Int, editorId)
      .query(`
        SELECT m.ManuscriptID, m.Title, m.CurrentVersion, m.CurrentStatus
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE m.ManuscriptID = @ManuscriptID
          AND ${EDITOR_PUB_CONDITION}
      `);

    const manuscript = msRes.recordset[0];
    if (!manuscript) {
      return res.status(404).json({
        message: 'Manuscript not found.',
      });
    }

    if (manuscript.CurrentStatus !== 'UnderReview') {
      return res.status(409).json({
        message: 'Reviewers can only be replaced while the manuscript is UnderReview.',
      });
    }

    const currentVersion = manuscript.CurrentVersion || 1;

    const rejRes = await pool.request()
      .input('AssignmentID', sql.Int, rejectedAssignmentId)
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, currentVersion)
      .query(`
        SELECT *
        FROM ReviewAssignments
        WHERE AssignmentID = @AssignmentID
          AND ManuscriptID = @ManuscriptID
          AND VersionNumber = @VersionNumber
          AND AssignmentStatus = 'Rejected'
      `);

    const rejectedAssignment = rejRes.recordset[0];
    if (!rejectedAssignment) {
      return res.status(404).json({
        message: 'Rejected assignment not found for the current manuscript version.',
      });
    }

    const revRes = await pool.request()
      .input('UserID', sql.Int, newReviewerId)
      .query(`
        SELECT UserID, FullName
        FROM Users
        WHERE UserID = @UserID
          AND Role = 'Reviewer'
          AND IsApproved = 1
          AND (AccountStatus = 'Active' OR AccountStatus IS NULL)
      `);

    if (revRes.recordset.length === 0) {
      return res.status(400).json({
        message: 'The selected reviewer does not exist or is not an approved Reviewer.',
      });
    }

    const allAssignRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('VersionNumber', sql.Int, currentVersion)
      .query(`
        SELECT AssignmentID, ReviewerID, AssignmentStatus
        FROM ReviewAssignments
        WHERE ManuscriptID = @ManuscriptID AND VersionNumber = @VersionNumber
      `);

    const assignments = allAssignRes.recordset;
    const activeAssignments = assignments.filter((a) => a.AssignmentStatus !== 'Rejected');

    if (activeAssignments.length >= 2) {
      return res.status(409).json({
        message: 'Two active reviewer assignments already exist for this version.',
      });
    }

    if (assignments.some((a) => a.ReviewerID === newReviewerId)) {
      return res.status(409).json({
        message: 'This reviewer has already been assigned to this manuscript version.',
      });
    }

    const dueDate = parsedDueDate || rejectedAssignment.DueDate || null;
    const allowedDocsRaw = rejectedAssignment.AllowedDocuments || 'Original';

    const transaction = new sql.Transaction(pool);
    await transaction.begin();

    try {
      const insRes = await new sql.Request(transaction)
        .input('ManuscriptID', sql.Int, manuscriptId)
        .input('VersionNumber', sql.Int, currentVersion)
        .input('ReviewerID', sql.Int, newReviewerId)
        .input('DueDate', sql.DateTime, dueDate)
        .input('AllowedDocuments', sql.NVarChar, allowedDocsRaw)
        .query(`
          INSERT INTO ReviewAssignments (ManuscriptID, VersionNumber, ReviewerID, DueDate, AssignmentStatus, AllowedDocuments)
          OUTPUT INSERTED.*
          VALUES (@ManuscriptID, @VersionNumber, @ReviewerID, @DueDate, 'Pending', @AllowedDocuments)
        `);

      const newAssignment = insRes.recordset[0];

      await new sql.Request(transaction)
        .input('ManuscriptID', sql.Int, manuscriptId)
        .input('Status', sql.NVarChar, 'UnderReview')
        .input('Remarks', sql.NVarChar, `Replacement reviewer assigned for Version ${currentVersion}.`)
        .input('UpdatedBy', sql.Int, editorId)
        .query(`
          INSERT INTO ManuscriptHistory (ManuscriptID, Status, Remarks, UpdatedBy)
          VALUES (@ManuscriptID, @Status, @Remarks, @UpdatedBy)
        `);

      await new sql.Request(transaction)
        .input('UserID', sql.Int, newReviewerId)
        .input('Title', sql.NVarChar, 'New Manuscript Review Assignment')
        .input(
          'Message',
          sql.NVarChar,
          `You have been assigned to review "${manuscript.Title}" (Version ${currentVersion}).`
        )
        .input('RelatedManuscriptID', sql.Int, manuscriptId)
        .input('TargetType', sql.NVarChar, 'Assignment')
        .input('TargetID', sql.Int, newAssignment.AssignmentID)
        .query(`
          INSERT INTO Notifications (UserID, Title, Message, RelatedManuscriptID, TargetType, TargetID)
          VALUES (@UserID, @Title, @Message, @RelatedManuscriptID, @TargetType, @TargetID)
        `);

      await transaction.commit();

      return res.status(201).json({
        message: 'Replacement reviewer assigned successfully.',
        assignment: {
          ...newAssignment,
          AllowedDocuments: parseAllowedDocs(newAssignment.AllowedDocuments),
        },
      });
    } catch (txErr) {
      await transaction.rollback();
      throw txErr;
    }
  } catch (error) {
    console.error('Replace rejected reviewer error:', error);
    return res.status(500).json({
      message: 'Failed to replace rejected reviewer.',
      error: error.message,
    });
  }
};

// 10. PATCH /api/editor/manuscripts/:id/desk-reject
const deskRejectManuscript = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    const { Remarks } = req.body;

    if (!manuscriptId) {
      return res.status(400).json({
        message: 'Invalid manuscript ID.',
      });
    }

    if (typeof Remarks !== 'string' || !Remarks.trim()) {
      return res.status(400).json({
        message: 'Desk rejection remarks are required.',
      });
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('EditorID', sql.Int, req.user.UserID)
      .query(`
        SELECT m.ManuscriptID, m.Title, m.MainAuthorID, m.CurrentStatus
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE m.ManuscriptID = @ManuscriptID
          AND ${EDITOR_PUB_CONDITION}
      `);

    const manuscript = msRes.recordset[0];
    if (!manuscript) {
      return res.status(404).json({
        message: 'Manuscript not found in your assigned publications.',
      });
    }

    if (manuscript.CurrentStatus !== 'Submitted') {
      return res.status(409).json({
        message: 'Only newly submitted manuscripts can be desk rejected.',
      });
    }

    const assignCountRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .query('SELECT COUNT(*) AS cnt FROM ReviewAssignments WHERE ManuscriptID = @ManuscriptID');

    if (assignCountRes.recordset[0].cnt > 0) {
      return res.status(409).json({
        message: 'This manuscript already has reviewer assignments.',
      });
    }

    const cleanRemarks = Remarks.trim();
    const transaction = new sql.Transaction(pool);
    await transaction.begin();

    try {
      await new sql.Request(transaction)
        .input('ManuscriptID', sql.Int, manuscriptId)
        .query(`UPDATE Manuscripts SET CurrentStatus = 'DeskRejected' WHERE ManuscriptID = @ManuscriptID`);

      await new sql.Request(transaction)
        .input('ManuscriptID', sql.Int, manuscriptId)
        .input('Status', sql.NVarChar, 'DeskRejected')
        .input('Remarks', sql.NVarChar, cleanRemarks)
        .input('UpdatedBy', sql.Int, req.user.UserID)
        .query(`
          INSERT INTO ManuscriptHistory (ManuscriptID, Status, Remarks, UpdatedBy)
          VALUES (@ManuscriptID, @Status, @Remarks, @UpdatedBy)
        `);

      await new sql.Request(transaction)
        .input('UserID', sql.Int, manuscript.MainAuthorID)
        .input('Title', sql.NVarChar, 'Manuscript Desk Rejected')
        .input(
          'Message',
          sql.NVarChar,
          `Your manuscript "${manuscript.Title}" was desk rejected. Editor remarks: ${cleanRemarks}`
        )
        .input('RelatedManuscriptID', sql.Int, manuscriptId)
        .input('TargetType', sql.NVarChar, 'Manuscript')
        .input('TargetID', sql.Int, manuscriptId)
        .query(`
          INSERT INTO Notifications (UserID, Title, Message, RelatedManuscriptID, TargetType, TargetID)
          VALUES (@UserID, @Title, @Message, @RelatedManuscriptID, @TargetType, @TargetID)
        `);

      await transaction.commit();

      return res.status(200).json({
        message: 'Manuscript desk rejected successfully.',
        manuscript: {
          ManuscriptID: manuscript.ManuscriptID,
          CurrentStatus: 'DeskRejected',
        },
      });
    } catch (txErr) {
      await transaction.rollback();
      throw txErr;
    }
  } catch (error) {
    console.error('Desk reject manuscript error:', error);
    return res.status(500).json({
      message: 'Failed to desk reject manuscript.',
      error: error.message,
    });
  }
};

// --- LEGACY COMPATIBILITY CONTROLLERS (For existing Flutter screens) ---

// 11. GET /api/editor/reviews
const getAllEditorReviews = async (req, res) => {
  try {
    const pool = await poolPromise;
    const result = await pool.request()
      .input('EditorID', sql.Int, req.user.UserID)
      .query(`
        SELECT
          ra.AssignmentID,
          ra.ManuscriptID,
          ra.VersionNumber,
          ra.ReviewerID,
          ra.DueDate,
          ra.AssignmentStatus,
          ra.AssignedDate,
          m.Title AS ManuscriptTitle,
          m.CurrentStatus AS ManuscriptStatus,
          u.FullName AS ReviewerName,
          u.Email AS ReviewerEmail,
          r.ReviewID,
          r.Score,
          r.CommentsForAuthor,
          r.ConfidentialCommentsForEditor,
          r.Recommendation,
          r.SubmittedDate
        FROM ReviewAssignments ra
        INNER JOIN Manuscripts m ON ra.ManuscriptID = m.ManuscriptID
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        INNER JOIN Users u ON ra.ReviewerID = u.UserID
        LEFT JOIN Reviews r ON ra.AssignmentID = r.AssignmentID
        WHERE ${EDITOR_PUB_CONDITION}
        ORDER BY ra.AssignedDate DESC
      `);

    const reviews = result.recordset.map((row) => ({
      AssignmentID: row.AssignmentID,
      ManuscriptID: row.ManuscriptID,
      ManuscriptTitle: row.ManuscriptTitle,
      ManuscriptStatus: row.ManuscriptStatus,
      VersionNumber: row.VersionNumber,
      ReviewerID: row.ReviewerID,
      ReviewerName: row.ReviewerName,
      ReviewerEmail: row.ReviewerEmail,
      Status: row.ReviewID ? 'Completed' : row.AssignmentStatus,
      DueDate: row.DueDate,
      ReviewID: row.ReviewID,
      Score: row.Score,
      Recommendation: row.Recommendation,
      CommentsForAuthor: row.CommentsForAuthor,
      ConfidentialComments: row.ConfidentialCommentsForEditor,
      ConfidentialCommentsForEditor: row.ConfidentialCommentsForEditor,
      SubmittedDate: row.SubmittedDate,
    }));

    return res.status(200).json({ count: reviews.length, reviews });
  } catch (error) {
    console.error('Get all editor reviews error:', error);
    return res.status(500).json({ message: 'Failed to load peer reviews.', error: error.message });
  }
};

// 12. POST & PATCH /api/editor/manuscripts/:id/desk-clean
const deskCleanManuscript = async (req, res) => {
  try {
    const manuscriptId = parseId(req.params.id);
    const Action = req.body.Action || req.body.decision || req.body.status;
    const Remarks = req.body.Remarks ?? req.body.remarks;
    const allowedActions = ['DeskAccepted', 'DeskRejected'];

    if (!manuscriptId) {
      return res.status(400).json({ message: 'Invalid manuscript ID.' });
    }
    if (!allowedActions.includes(Action)) {
      return res.status(400).json({ message: 'Action/decision must be DeskAccepted or DeskRejected.' });
    }

    const pool = await poolPromise;
    const msRes = await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('EditorID', sql.Int, req.user.UserID)
      .query(`
        SELECT m.ManuscriptID, m.Title, m.MainAuthorID, m.CurrentStatus, m.CurrentVersion
        FROM Manuscripts m
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE m.ManuscriptID = @ManuscriptID
          AND ${EDITOR_PUB_CONDITION}
      `);

    const manuscript = msRes.recordset[0];
    if (!manuscript) {
      return res.status(404).json({ message: 'Manuscript not found in your assigned publications.' });
    }

    if (!['Submitted', 'RevisionSubmitted'].includes(manuscript.CurrentStatus)) {
      return res.status(409).json({
        message: 'Desk Clean can only be performed on newly submitted or revised manuscripts.',
      });
    }

    const cleanRemarks =
      Remarks && typeof Remarks === 'string' && Remarks.trim()
        ? Remarks.trim()
        : Action === 'DeskAccepted'
          ? 'Format verified and desk accepted.'
          : 'Format check failed (Desk Rejected).';

    await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('Action', sql.NVarChar, Action)
      .query('UPDATE Manuscripts SET CurrentStatus = @Action WHERE ManuscriptID = @ManuscriptID');

    await pool.request()
      .input('ManuscriptID', sql.Int, manuscriptId)
      .input('Status', sql.NVarChar, Action)
      .input('Remarks', sql.NVarChar, cleanRemarks)
      .input('UpdatedBy', sql.Int, req.user.UserID)
      .query(`
        INSERT INTO ManuscriptHistory (ManuscriptID, Status, Remarks, UpdatedBy)
        VALUES (@ManuscriptID, @Status, @Remarks, @UpdatedBy)
      `);

    await pool.request()
      .input('UserID', sql.Int, manuscript.MainAuthorID)
      .input('Title', sql.NVarChar, Action === 'DeskAccepted' ? 'Manuscript Passed Desk Check' : 'Manuscript Desk Rejected')
      .input(
        'Message',
        sql.NVarChar,
        `Your manuscript "${manuscript.Title}" (v${manuscript.CurrentVersion}) status is now ${Action}. Remarks: ${cleanRemarks}`
      )
      .input('RelatedManuscriptID', sql.Int, manuscriptId)
      .input('TargetType', sql.NVarChar, 'Manuscript')
      .input('TargetID', sql.Int, manuscriptId)
      .query(`
        INSERT INTO Notifications (UserID, Title, Message, RelatedManuscriptID, TargetType, TargetID)
        VALUES (@UserID, @Title, @Message, @RelatedManuscriptID, @TargetType, @TargetID)
      `);

    return res.status(200).json({
      message: `Manuscript ${Action} successfully.`,
      manuscript: {
        ManuscriptID: manuscript.ManuscriptID,
        CurrentStatus: Action,
      },
    });
  } catch (error) {
    console.error('Desk clean error:', error);
    return res.status(500).json({ message: 'Failed to complete desk clean.', error: error.message });
  }
};

// 13. GET /api/editor/manuscripts/:id/versions/:versionNumber/highlighted-file
const downloadHighlightedManuscript = async (req, res) => {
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
      .input('EditorID', sql.Int, req.user.UserID)
      .query(`
        SELECT mv.HighlightedFilePath
        FROM ManuscriptVersions mv
        INNER JOIN Manuscripts m ON mv.ManuscriptID = m.ManuscriptID
        INNER JOIN Publications p ON m.PublicationID = p.PublicationID
        WHERE mv.ManuscriptID = @ManuscriptID
          AND mv.VersionNumber = @VersionNumber
          AND ${EDITOR_PUB_CONDITION}
      `);

    const version = verRes.recordset[0];
    if (!version || !version.HighlightedFilePath) {
      return res.status(404).json({ message: 'Highlighted comments revision file not found for this version.' });
    }

    const relativePath = version.HighlightedFilePath.replace(/^\/+/, '');
    const uploadDirectory = path.resolve(process.cwd(), 'uploads', 'manuscripts');
    const absoluteFilePath = path.resolve(process.cwd(), relativePath);

    if (!absoluteFilePath.startsWith(uploadDirectory + path.sep)) {
      return res.status(403).json({ message: 'Invalid highlighted file path.' });
    }

    await fs.access(absoluteFilePath);
    return res.download(absoluteFilePath, path.basename(absoluteFilePath));
  } catch (error) {
    if (error.code === 'ENOENT') {
      return res.status(404).json({ message: 'Highlighted file not found on the server.' });
    }
    console.error('Download highlighted manuscript error:', error);
    return res.status(500).json({ message: 'Failed to download highlighted revision.', error: error.message });
  }
};

module.exports = {
  getEditorPublications,
  getEditorManuscripts,
  getEditorManuscriptById,
  getMatchingReviewers,
  downloadEditorManuscript,
  assignReviewers,
  getManuscriptReviews,
  makeFinalDecision,
  replaceRejectedReviewer,
  deskRejectManuscript,
  getAllEditorReviews,
  deskCleanManuscript,
  downloadHighlightedManuscript,
};