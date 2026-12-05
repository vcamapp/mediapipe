// The x86_64 slice only has to link and load: the package's Swift API is
// compiled for arm64 only, so x86_64 code never references the Mp* C API.
// It carries the same version symbols as the arm64 slice.
const double MediaPipeTasksVisionCVersionNumber = MEDIAPIPE_PACKAGE_BUILD;
const unsigned char MediaPipeTasksVisionCVersionString[] = "@(#)PROGRAM:MediaPipeTasksVisionC  PROJECT:MediaPipeTasksVisionC-" MEDIAPIPE_PACKAGE_BUILD_STRING "\n";
