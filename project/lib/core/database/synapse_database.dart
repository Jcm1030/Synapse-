import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Local, persistent storage for SYNAPSE research data.
///
/// This service creates the initial schema only. Higher-level repositories
/// should use this database rather than opening separate database instances.
class SynapseDatabase {
  SynapseDatabase._();

  static final SynapseDatabase instance = SynapseDatabase._();

  static const int _databaseVersion = 13;
  static const String _databaseName = 'synapse.db';

  Database? _database;

  Future<Database> get database async {
    final existing = _database;
    if (existing != null && existing.isOpen) {
      return existing;
    }

    final databaseDirectory = await getDatabasesPath();
    final databasePath = p.join(databaseDirectory, _databaseName);

    final opened = await openDatabase(
      databasePath,
      version: _databaseVersion,
      onConfigure: _configure,
      onCreate: _createSchema,
      onUpgrade: _upgradeSchema,
    );

    _database = opened;
    return opened;
  }

  Future<void> _configure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> _createSchema(Database db, int version) async {
    await db.execute('''
      CREATE TABLE knowledge_nodes (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        content TEXT NOT NULL DEFAULT '',
        node_type TEXT NOT NULL DEFAULT 'concept',
        verification_status TEXT NOT NULL DEFAULT 'unverified',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE knowledge_edges (
        id TEXT PRIMARY KEY,
        source_node_id TEXT NOT NULL,
        target_node_id TEXT NOT NULL,
        relation_type TEXT NOT NULL,
        confidence REAL NOT NULL DEFAULT 0.0,
        created_at TEXT NOT NULL,
        FOREIGN KEY (source_node_id) REFERENCES knowledge_nodes(id)
          ON DELETE CASCADE,
        FOREIGN KEY (target_node_id) REFERENCES knowledge_nodes(id)
          ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE experiments (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        research_question TEXT NOT NULL DEFAULT '',
        protocol TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'planned',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE hypotheses (
        id TEXT PRIMARY KEY,
        experiment_id TEXT,
        title TEXT NOT NULL,
        statement TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'proposed',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (experiment_id) REFERENCES experiments(id)
          ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE evidence (
        id TEXT PRIMARY KEY,
        hypothesis_id TEXT,
        experiment_id TEXT,
        evidence_type TEXT NOT NULL DEFAULT 'observation',
        description TEXT NOT NULL,
        source_reference TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        title TEXT NOT NULL DEFAULT '',
        source_type TEXT NOT NULL DEFAULT 'observation',
        author TEXT,
        published_at TEXT,
        retrieved_at TEXT,
        assessment_json TEXT,
        FOREIGN KEY (hypothesis_id) REFERENCES hypotheses(id)
          ON DELETE SET NULL,
        FOREIGN KEY (experiment_id) REFERENCES experiments(id)
          ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE memory_records (
        id TEXT PRIMARY KEY,
        category TEXT NOT NULL DEFAULT 'general',
        content TEXT NOT NULL,
        source TEXT NOT NULL DEFAULT 'local',
        created_at TEXT NOT NULL
      )
    ''');

    await _createResearchTasksTable(db);
    await _createSelfModelTable(db);
    await _createResearchCheckpointsTable(db);
    await _createSystemIncidentsTable(db);
    await _createEvidenceContradictionsTable(db);
    await _createResearchSynthesesTable(db);
    await _createKnowledgeClaimReviewsTable(db);
    await _createResearchReproducibilityReviewsTable(db);
    await _createKnowledgeClaimEvidenceLinksTable(db);
    await _createKnowledgeClaimHypothesisLinksTable(db);

    await db.execute(
      'CREATE INDEX idx_knowledge_edges_source ON knowledge_edges(source_node_id)',
    );
    await db.execute(
      'CREATE INDEX idx_knowledge_edges_target ON knowledge_edges(target_node_id)',
    );
    await db.execute(
      'CREATE INDEX idx_hypotheses_experiment ON hypotheses(experiment_id)',
    );
    await db.execute(
      'CREATE INDEX idx_evidence_hypothesis ON evidence(hypothesis_id)',
    );
    await db.execute(
      'CREATE INDEX idx_memory_records_created ON memory_records(created_at)',
    );
  }

  Future<void> _createResearchTasksTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE research_tasks (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        task_type TEXT NOT NULL DEFAULT 'research',
        status TEXT NOT NULL DEFAULT 'queued',
        priority INTEGER NOT NULL DEFAULT 3,
        parent_task_id TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        scheduled_at TEXT,
        started_at TEXT,
        completed_at TEXT,
        failure_reason TEXT,
        result_json TEXT,
        attempt_count INTEGER NOT NULL DEFAULT 0,
        max_attempts INTEGER NOT NULL DEFAULT 3,
        FOREIGN KEY (parent_task_id) REFERENCES research_tasks(id)
          ON DELETE SET NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_research_tasks_status_priority '
      'ON research_tasks(status, priority)',
    );
    await db.execute(
      'CREATE INDEX idx_research_tasks_parent '
      'ON research_tasks(parent_task_id)',
    );
  }

  Future<void> _createResearchCheckpointsTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE research_checkpoints (
        checkpoint_id TEXT PRIMARY KEY,
        request_id TEXT NOT NULL,
        phase TEXT NOT NULL,
        schema_version INTEGER NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        checkpoint_json TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_research_checkpoints_request_updated '
      'ON research_checkpoints(request_id, updated_at)',
    );
  }

  Future<void> _createEvidenceContradictionsTable(
    DatabaseExecutor db,
  ) async {
    await db.execute('''
      CREATE TABLE evidence_contradictions (
        id TEXT PRIMARY KEY,
        first_evidence_id TEXT NOT NULL,
        second_evidence_id TEXT NOT NULL,
        knowledge_node_id TEXT,
        description TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'open',
        created_at TEXT NOT NULL,
        reviewed_at TEXT,
        resolution_note TEXT,
        CHECK (first_evidence_id <> second_evidence_id),
        CHECK (status IN ('open', 'contested', 'resolved')),
        FOREIGN KEY (first_evidence_id) REFERENCES evidence(id)
          ON DELETE CASCADE,
        FOREIGN KEY (second_evidence_id) REFERENCES evidence(id)
          ON DELETE CASCADE,
        FOREIGN KEY (knowledge_node_id) REFERENCES knowledge_nodes(id)
          ON DELETE SET NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_evidence_contradictions_first '
      'ON evidence_contradictions(first_evidence_id, created_at)',
    );
    await db.execute(
      'CREATE INDEX idx_evidence_contradictions_second '
      'ON evidence_contradictions(second_evidence_id, created_at)',
    );
    await db.execute(
      'CREATE INDEX idx_evidence_contradictions_node '
      'ON evidence_contradictions(knowledge_node_id, created_at)',
    );
  }

  Future<void> _createResearchSynthesesTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE research_syntheses (
        synthesis_id TEXT PRIMARY KEY,
        session_id TEXT NOT NULL,
        checkpoint_id TEXT,
        knowledge_node_id TEXT,
        supersedes_id TEXT,
        method_version TEXT NOT NULL,
        synthesis_json TEXT NOT NULL,
        input_snapshot_json TEXT NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (checkpoint_id) REFERENCES research_checkpoints(checkpoint_id)
          ON DELETE SET NULL,
        FOREIGN KEY (knowledge_node_id) REFERENCES knowledge_nodes(id)
          ON DELETE SET NULL,
        FOREIGN KEY (supersedes_id) REFERENCES research_syntheses(synthesis_id)
          ON DELETE SET NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_research_syntheses_session_created '
      'ON research_syntheses(session_id, created_at)',
    );
    await db.execute(
      'CREATE INDEX idx_research_syntheses_knowledge_node '
      'ON research_syntheses(knowledge_node_id, created_at)',
    );
  }

  Future<void> _createKnowledgeClaimReviewsTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE knowledge_claim_reviews (
        review_id TEXT PRIMARY KEY,
        knowledge_node_id TEXT NOT NULL,
        previous_status TEXT NOT NULL,
        new_status TEXT NOT NULL,
        rationale TEXT NOT NULL,
        reviewed_by TEXT NOT NULL,
        synthesis_id TEXT,
        evidence_ids_json TEXT NOT NULL,
        contradiction_ids_json TEXT NOT NULL,
        rules_version TEXT NOT NULL,
        created_at TEXT NOT NULL,
        CHECK (new_status IN ('proposed', 'supported', 'contested', 'verified')),
        FOREIGN KEY (knowledge_node_id) REFERENCES knowledge_nodes(id)
          ON DELETE RESTRICT,
        FOREIGN KEY (synthesis_id) REFERENCES research_syntheses(synthesis_id)
          ON DELETE SET NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_knowledge_claim_reviews_node_time '
      'ON knowledge_claim_reviews(knowledge_node_id, created_at)',
    );
    // Review history is append-only: corrections are new review events.
    await db.execute('''
      CREATE TRIGGER prevent_knowledge_claim_review_update
      BEFORE UPDATE ON knowledge_claim_reviews
      BEGIN
        SELECT RAISE(ABORT, 'knowledge claim reviews are immutable');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER prevent_knowledge_claim_review_delete
      BEFORE DELETE ON knowledge_claim_reviews
      BEGIN
        SELECT RAISE(ABORT, 'knowledge claim reviews are immutable');
      END
    ''');
  }

  Future<void> _createResearchReproducibilityReviewsTable(
    DatabaseExecutor db,
  ) async {
    await db.execute('''
      CREATE TABLE research_reproducibility_reviews (
        review_id TEXT PRIMARY KEY,
        synthesis_id TEXT NOT NULL,
        session_id TEXT NOT NULL,
        method_version TEXT NOT NULL,
        outcome TEXT NOT NULL,
        comparison_json TEXT NOT NULL,
        created_at TEXT NOT NULL,
        CHECK (outcome IN ('unchanged', 'changed', 'incomplete', 'inconclusive')),
        FOREIGN KEY (synthesis_id) REFERENCES research_syntheses(synthesis_id)
          ON DELETE RESTRICT
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_reproducibility_reviews_synthesis_time '
      'ON research_reproducibility_reviews(synthesis_id, created_at)',
    );
    await db.execute('''
      CREATE TRIGGER prevent_reproducibility_review_update
      BEFORE UPDATE ON research_reproducibility_reviews
      BEGIN
        SELECT RAISE(ABORT, 'reproducibility reviews are immutable');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER prevent_reproducibility_review_delete
      BEFORE DELETE ON research_reproducibility_reviews
      BEGIN
        SELECT RAISE(ABORT, 'reproducibility reviews are immutable');
      END
    ''');
  }

  Future<void> _createKnowledgeClaimHypothesisLinksTable(
    DatabaseExecutor db,
  ) async {
    await db.execute('''
      CREATE TABLE knowledge_claim_hypothesis_links (
        id TEXT PRIMARY KEY,
        knowledge_node_id TEXT NOT NULL,
        hypothesis_id TEXT NOT NULL,
        synthesis_id TEXT NOT NULL,
        conclusion_id TEXT NOT NULL,
        relation TEXT NOT NULL DEFAULT 'evaluates',
        created_at TEXT NOT NULL,
        CHECK (relation = 'evaluates'),
        FOREIGN KEY (knowledge_node_id) REFERENCES knowledge_nodes(id)
          ON DELETE RESTRICT,
        FOREIGN KEY (hypothesis_id) REFERENCES hypotheses(id)
          ON DELETE RESTRICT,
        FOREIGN KEY (synthesis_id) REFERENCES research_syntheses(synthesis_id)
          ON DELETE RESTRICT,
        UNIQUE (knowledge_node_id, hypothesis_id, synthesis_id, conclusion_id)
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_claim_hypothesis_links_node_time '
      'ON knowledge_claim_hypothesis_links(knowledge_node_id, created_at)',
    );
    await db.execute(
      'CREATE INDEX idx_claim_hypothesis_links_hypothesis '
      'ON knowledge_claim_hypothesis_links(hypothesis_id, created_at)',
    );
    await db.execute('''
      CREATE TRIGGER prevent_claim_hypothesis_link_update
      BEFORE UPDATE ON knowledge_claim_hypothesis_links
      BEGIN
        SELECT RAISE(ABORT, 'claim hypothesis links are immutable');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER prevent_claim_hypothesis_link_delete
      BEFORE DELETE ON knowledge_claim_hypothesis_links
      BEGIN
        SELECT RAISE(ABORT, 'claim hypothesis links are immutable');
      END
    ''');
  }

  Future<void> _createKnowledgeClaimEvidenceLinksTable(
    DatabaseExecutor db,
  ) async {
    await db.execute('''
      CREATE TABLE knowledge_claim_evidence_links (
        id TEXT PRIMARY KEY,
        knowledge_node_id TEXT NOT NULL,
        evidence_id TEXT NOT NULL,
        synthesis_id TEXT NOT NULL,
        conclusion_id TEXT NOT NULL,
        relation TEXT NOT NULL,
        created_at TEXT NOT NULL,
        CHECK (relation IN ('supports', 'refutes', 'qualifies', 'unresolved')),
        FOREIGN KEY (knowledge_node_id) REFERENCES knowledge_nodes(id)
          ON DELETE RESTRICT,
        FOREIGN KEY (evidence_id) REFERENCES evidence(id)
          ON DELETE RESTRICT,
        FOREIGN KEY (synthesis_id) REFERENCES research_syntheses(synthesis_id)
          ON DELETE RESTRICT,
        UNIQUE (knowledge_node_id, evidence_id, synthesis_id, conclusion_id, relation)
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_claim_evidence_links_node_time '
      'ON knowledge_claim_evidence_links(knowledge_node_id, created_at)',
    );
    await db.execute(
      'CREATE INDEX idx_claim_evidence_links_evidence '
      'ON knowledge_claim_evidence_links(evidence_id, created_at)',
    );
    await db.execute('''
      CREATE TRIGGER prevent_claim_evidence_link_update
      BEFORE UPDATE ON knowledge_claim_evidence_links
      BEGIN
        SELECT RAISE(ABORT, 'claim evidence links are immutable');
      END
    ''');
    await db.execute('''
      CREATE TRIGGER prevent_claim_evidence_link_delete
      BEFORE DELETE ON knowledge_claim_evidence_links
      BEGIN
        SELECT RAISE(ABORT, 'claim evidence links are immutable');
      END
    ''');
  }

  Future<void> _createSystemIncidentsTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE system_incidents (
        id TEXT PRIMARY KEY,
        component_id TEXT NOT NULL,
        severity TEXT NOT NULL,
        code TEXT NOT NULL,
        message TEXT NOT NULL,
        details_json TEXT NOT NULL DEFAULT '{}',
        occurred_at TEXT NOT NULL,
        recovery_attempts INTEGER NOT NULL DEFAULT 0,
        recovery_status TEXT NOT NULL DEFAULT 'not_attempted',
        resolved_at TEXT
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_system_incidents_component_time '
      'ON system_incidents(component_id, occurred_at)',
    );
    await db.execute(
      'CREATE INDEX idx_system_incidents_recovery '
      'ON system_incidents(recovery_status, occurred_at)',
    );
  }

  Future<void> _createSelfModelTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE self_model_records (
        id TEXT PRIMARY KEY,
        category TEXT NOT NULL,
        content TEXT NOT NULL,
        confidence REAL NOT NULL DEFAULT 0.5,
        verification_status TEXT NOT NULL DEFAULT 'unverified',
        source TEXT NOT NULL DEFAULT 'self_observation',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_self_model_category ON self_model_records(category)',
    );
    await db.execute(
      'CREATE INDEX idx_self_model_updated ON self_model_records(updated_at)',
    );
  }

  Future<void> _upgradeEvidenceProvenance(DatabaseExecutor db) async {
    await db.execute(
      "ALTER TABLE evidence ADD COLUMN title TEXT NOT NULL DEFAULT ''",
    );
    await db.execute(
      "ALTER TABLE evidence ADD COLUMN source_type TEXT NOT NULL DEFAULT 'observation'",
    );
    await db.execute('ALTER TABLE evidence ADD COLUMN author TEXT');
    await db.execute('ALTER TABLE evidence ADD COLUMN published_at TEXT');
    await db.execute('ALTER TABLE evidence ADD COLUMN retrieved_at TEXT');
    await db.execute('ALTER TABLE evidence ADD COLUMN assessment_json TEXT');

    // Preserve legacy records by deriving their initial metadata from the
    // fields already stored. No old evidence or source reference is discarded.
    await db.execute(
      "UPDATE evidence SET title = description WHERE title = ''",
    );
    await db.execute(
      "UPDATE evidence SET retrieved_at = created_at WHERE retrieved_at IS NULL",
    );
  }

  Future<void> _upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await _createResearchTasksTable(db);
    }
    if (oldVersion < 3) {
      await _createSelfModelTable(db);
    }
    if (oldVersion >= 2 && oldVersion < 4) {
      await db.execute(
        'ALTER TABLE research_tasks ADD COLUMN result_json TEXT',
      );
    }
    if (oldVersion < 5) {
      await _createResearchCheckpointsTable(db);
    }
    if (oldVersion < 6) {
      await _createSystemIncidentsTable(db);
    }
    if (oldVersion < 7) {
      await _upgradeEvidenceProvenance(db);
    }
    if (oldVersion < 8) {
      await _createEvidenceContradictionsTable(db);
    }
    if (oldVersion < 9) {
      await _createResearchSynthesesTable(db);
    }
    if (oldVersion < 10) {
      await _createKnowledgeClaimReviewsTable(db);
    }
    if (oldVersion < 11) {
      await _createResearchReproducibilityReviewsTable(db);
    }
    if (oldVersion < 12) {
      await _createKnowledgeClaimEvidenceLinksTable(db);
    }
    if (oldVersion < 13) {
      await _createKnowledgeClaimHypothesisLinksTable(db);
    }
  }

  /// Runs SQLite's non-destructive quick integrity check.
  Future<void> verifyIntegrity() async {
    final db = await database;
    final rows = await db.rawQuery('PRAGMA quick_check');
    final result = rows.isEmpty ? null : rows.first.values.first;
    if (result != 'ok') {
      throw StateError('SQLite integrity check failed: $result');
    }
  }

  /// Returns the names of application tables currently stored in SQLite.
  Future<List<String>> getUserTableNames() async {
    final db = await database;
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master "
      "WHERE type = 'table' AND name NOT LIKE 'sqlite_%' "
      'ORDER BY name',
    );
    return rows.map((row) => row['name'] as String).toList();
  }

  /// Closes the database connection. Stored data remains on the device.
  Future<void> close() async {
    final current = _database;
    _database = null;
    if (current != null && current.isOpen) {
      await current.close();
    }
  }
}
