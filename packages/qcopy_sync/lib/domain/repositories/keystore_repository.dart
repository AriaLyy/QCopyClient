/// Domain-layer repository contract for device credential management.
///
/// Use cases in the domain layer depend on this abstraction (DIP). It
/// reuses the platform [KeyStoreInterface] contract — both are abstract and
/// live within qcopy_sync, so the domain does not depend on any concrete
/// platform implementation. Each app injects a platform [KeyStoreInterface]
/// implementation that consequently satisfies this repository.
///
/// Keeping a dedicated domain type (rather than referencing
/// [KeyStoreInterface] directly from use cases) preserves Clean Architecture
/// layering: domain vocabulary stays independent of the platform injection
/// vocabulary, and future domain-only methods can be added here without
/// touching the platform contract.
library;

import '../../platform/keystore_interface.dart';

/// Domain repository for the device ed25519 credential.
///
/// Any object that implements [KeyStoreInterface] also satisfies this
/// repository, so the platform implementation is directly injectable.
abstract class KeyStoreRepository implements KeyStoreInterface {}
