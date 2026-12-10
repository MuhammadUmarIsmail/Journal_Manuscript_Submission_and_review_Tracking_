const express = require('express');
const router = express.Router();

const {
  getAdministratorPublications,
  getAdministratorPublicationById,
  getApprovedEditors,
  updateAdministratorPublication,
  getAdministratorPublicationManuscripts,
  assignEditorToPublication,
} = require('../Controller/administrator.controller');

const { protect, authorize } = require('../middleware/auth.middleware');

// Only approved Administrators with valid login tokens can access these routes.
router.use(protect, authorize('Administrator'));

router.get('/publications', getAdministratorPublications);
router.get('/publications/:id', getAdministratorPublicationById);
router.get('/editors', getApprovedEditors);
router.patch('/publications/:id/assign-editor', assignEditorToPublication);
router.patch('/publications/:id', updateAdministratorPublication);
router.get('/publications/:id/manuscripts', getAdministratorPublicationManuscripts);

module.exports = router;