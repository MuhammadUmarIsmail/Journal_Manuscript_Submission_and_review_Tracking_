const express = require('express');
const router = express.Router();

const {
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
} = require('../Controller/editor.controller');

const { protect, authorize } = require('../middleware/auth.middleware');

// Only approved Editors can access these routes
router.use(protect, authorize('Editor'));

router.get('/publications', getEditorPublications);
router.get('/manuscripts', getEditorManuscripts);
router.get('/manuscripts/:id', getEditorManuscriptById);
router.get('/reviewers', getMatchingReviewers);
router.get('/reviews', getAllEditorReviews);

// Download manuscript versions (supports ?fileType=original|manuscript|response)
router.get('/manuscripts/:id/versions/:versionNumber/file', downloadEditorManuscript);
router.get('/manuscripts/:id/versions/:versionNumber/highlighted-file', downloadHighlightedManuscript);

// Reviewer assignment & replacement
router.post('/manuscripts/:id/assign-reviewers', assignReviewers);
router.post('/manuscripts/:id/replace-reviewer', replaceRejectedReviewer);

// Reviews & Decisions
router.get('/manuscripts/:id/reviews', getManuscriptReviews);
router.patch('/manuscripts/:id/decision', makeFinalDecision);
router.post('/manuscripts/:id/decision', makeFinalDecision);
router.patch('/manuscripts/:id/desk-reject', deskRejectManuscript);
router.post('/manuscripts/:id/desk-reject', deskRejectManuscript);
router.patch('/manuscripts/:id/desk-clean', deskCleanManuscript);
router.post('/manuscripts/:id/desk-clean', deskCleanManuscript);

module.exports = router;