const express = require('express');
const router = express.Router();
const path = require('path');
const fs = require('fs');
const multer = require('multer');

const {
  submitManuscript,
  getMyManuscripts,
  getMyManuscriptById,
  submitRevision,
  downloadManuscriptVersionFile,
} = require('../Controller/manuscript.controller');

const { protect, authorize } = require('../middleware/auth.middleware');

const uploadDir = path.join(process.cwd(), 'uploads', 'manuscripts');
if (!fs.existsSync(uploadDir)) {
  fs.mkdirSync(uploadDir, { recursive: true });
}

const storage = multer.diskStorage({
  destination: (req, file, cb) => cb(null, uploadDir),
  filename: (req, file, cb) => {
    const uniqueSuffix = `${Date.now()}-${Math.round(Math.random() * 1e9)}`;
    cb(null, `${uniqueSuffix}${path.extname(file.originalname).toLowerCase()}`);
  },
});

const upload = multer({
  storage,
  limits: { fileSize: 15 * 1024 * 1024 },
  fileFilter: (req, file, cb) => {
    const ext = path.extname(file.originalname).toLowerCase();
    if (!['.pdf', '.docx'].includes(ext)) {
      return cb(new Error('Only PDF and DOCX files are allowed.'));
    }
    cb(null, true);
  },
});

router.use(protect, authorize('Author'));

// List and details
router.get('/my', getMyManuscripts);
router.get('/:id', getMyManuscriptById);

// Submit manuscript (supports both 'ManuscriptFile' and 'file' field names)
router.post(
  '/',
  upload.fields([
    { name: 'ManuscriptFile', maxCount: 1 },
    { name: 'file', maxCount: 1 },
  ]),
  submitManuscript
);

// Submit revision (supports both groupmate & legacy Flutter field names)
router.post(
  '/:id/revisions',
  upload.fields([
    { name: 'RevisedManuscript', maxCount: 1 },
    { name: 'ResponseToReviewers', maxCount: 1 },
    { name: 'file', maxCount: 1 },
    { name: 'highlightedFile', maxCount: 1 },
    { name: 'responseFile', maxCount: 1 },
  ]),
  submitRevision
);

// Download version file
router.get(
  '/:id/versions/:versionNumber/files/:fileType',
  downloadManuscriptVersionFile
);

router.use((err, req, res, next) => {
  if (err instanceof multer.MulterError || err?.message?.includes('Only PDF and DOCX')) {
    return res.status(400).json({ message: err.message });
  }
  next(err);
});

module.exports = router;