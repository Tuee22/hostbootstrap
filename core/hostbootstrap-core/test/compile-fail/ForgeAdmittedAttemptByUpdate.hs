module ForgeAdmittedAttemptByUpdate where

import HostBootstrap.Harness.Evidence (AdmittedAttempt, Scope (Whole), admittedScope)

whole :: AdmittedAttempt -> AdmittedAttempt
whole admitted = admitted{admittedScope = Whole}
