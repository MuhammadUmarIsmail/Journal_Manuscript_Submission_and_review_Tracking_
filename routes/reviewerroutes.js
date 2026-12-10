const express = require('express');
const router = express.Router();

const {
  getMyAssignments,
  getAssignmentById,
  acceptAssignment,
  rejectAssignment,
  downloadAssignedManuscript,
  submitReview,
} = require('../Controller/reviewer.controller');

const { protect, authorize } = require('../middleware/auth.middleware');

// Only approved Reviewers can access these routes
router.use(protect, authorize('Reviewer'));

router.get('/assignments', getMyAssignments);
router.get('/assignments/:id', getAssignmentById);
router.patch('/assignments/:id/accept', acceptAssignment);
router.patch('/assignments/:id/reject', rejectAssignment);
router.get('/assignments/:id/file', downloadAssignedManuscript);
router.post('/assignments/:id/review', submitReview);

module.exports = router;