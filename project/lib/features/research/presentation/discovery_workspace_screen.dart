import 'dart:math';

import 'package:flutter/material.dart';

import '../../../shared/models/evidence_contradiction.dart';
import '../../../shared/models/experiment_record.dart';
import '../../../shared/models/hypothesis_record.dart';
import '../../../shared/models/research_synthesis_record.dart';
import '../data/evidence_contradiction_repository.dart';
import '../data/experiment_repository.dart';
import '../data/hypothesis_repository.dart';
import '../data/research_evidence_repository.dart';
import '../data/research_synthesis_repository.dart';
import '../domain/evidence_corroboration_analyzer.dart';
import '../domain/research_evidence.dart';

/// Workspace for experiments, hypotheses, sourced evidence, contradictions,
/// corroboration analysis, and immutable synthesis snapshots.
class DiscoveryWorkspaceScreen extends StatefulWidget {
  const DiscoveryWorkspaceScreen({super.key});

  @override
  State<DiscoveryWorkspaceScreen> createState() =>
      _DiscoveryWorkspaceScreenState();
}

class _DiscoveryWorkspaceScreenState extends State<DiscoveryWorkspaceScreen> {
  final ExperimentRepository _experimentRepo = ExperimentRepository();
  final HypothesisRepository _hypothesisRepo = HypothesisRepository();
  final ResearchEvidenceRepository _evidenceRepo = ResearchEvidenceRepository();
  final EvidenceContradictionRepository _contradictionRepo =
      EvidenceContradictionRepository();
  final ResearchSynthesisRepository _synthesisRepo =
      ResearchSynthesisRepository();
  final EvidenceCorroborationAnalyzer _corroborationAnalyzer =
      const EvidenceCorroborationAnalyzer();

  List<ExperimentRecord> _experiments = const [];
  List<HypothesisRecord> _hypotheses = const [];
  List<ResearchEvidence> _evidence = const [];
  List<EvidenceContradiction> _contradictions = const [];
  List<ResearchSynthesisRecord> _syntheses = const [];
  EvidenceCorroborationReport? _corroborationReport;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final experiments = await _experimentRepo.getAll(limit: 100);
      final hypotheses = await _hypothesisRepo.getAll(limit: 100);
      final evidence = await _evidenceRepo.getAll(limit: 100);
      final seenConflictIds = <String>{};
      final contradictions = <EvidenceContradiction>[];
      for (final item in evidence) {
        final rows = await _contradictionRepo.getForEvidence(item.id);
        for (final row in rows) {
          if (seenConflictIds.add(row.id)) {
            contradictions.add(row);
          }
        }
      }
      final syntheses = await _loadRecentSyntheses();
      if (!mounted) return;
      setState(() {
        _experiments = experiments;
        _hypotheses = hypotheses;
        _evidence = evidence;
        _contradictions = contradictions;
        _syntheses = syntheses;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<List<ResearchSynthesisRecord>> _loadRecentSyntheses() {
    return _synthesisRepo.getRecent(limit: 50);
  }

  Future<void> _createExperimentDialog() async {
    final titleController = TextEditingController();
    final questionController = TextEditingController();
    final protocolController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New Experiment'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleController,
                decoration: const InputDecoration(
                  labelText: 'Title',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: questionController,
                decoration: const InputDecoration(
                  labelText: 'Research question',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: protocolController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Protocol',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await _experimentRepo.create(
          title: titleController.text,
          researchQuestion: questionController.text,
          protocol: protocolController.text,
        );
        await _loadAll();
      } catch (error) {
        _showMessage('Failed to create experiment: $error');
      }
    }
    titleController.dispose();
    questionController.dispose();
    protocolController.dispose();
  }

  Future<void> _createHypothesisDialog() async {
    final titleController = TextEditingController();
    final statementController = TextEditingController();
    String? experimentId = _experiments.isEmpty ? null : _experiments.first.id;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('New Hypothesis'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: statementController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Testable statement',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_experiments.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    value: experimentId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Linked experiment (optional)',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('None'),
                      ),
                      ..._experiments.map(
                        (item) => DropdownMenuItem<String?>(
                          value: item.id,
                          child: Text(item.title, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => experimentId = value),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      try {
        await _hypothesisRepo.create(
          title: titleController.text,
          statement: statementController.text,
          experimentId: experimentId,
        );
        await _loadAll();
      } catch (error) {
        _showMessage('Failed to create hypothesis: $error');
      }
    }
    titleController.dispose();
    statementController.dispose();
  }

  Future<void> _createEvidenceDialog() async {
    final titleController = TextEditingController();
    final summaryController = TextEditingController();
    final sourceController = TextEditingController();
    var sourceType = 'paper';
    String? hypothesisId = _hypotheses.isEmpty ? null : _hypotheses.first.id;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Record Evidence'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Title',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: sourceController,
                  decoration: const InputDecoration(
                    labelText: 'Source URL / DOI / Reference',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: sourceType,
                  decoration: const InputDecoration(
                    labelText: 'Source type',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'paper', child: Text('paper')),
                    DropdownMenuItem(
                      value: 'observation',
                      child: Text('observation'),
                    ),
                    DropdownMenuItem(value: 'dataset', child: Text('dataset')),
                    DropdownMenuItem(
                      value: 'experiment',
                      child: Text('experiment'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => sourceType = value);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: summaryController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Summary',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_hypotheses.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    value: hypothesisId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Target hypothesis (optional)',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('None'),
                      ),
                      ..._hypotheses.map(
                        (item) => DropdownMenuItem<String?>(
                          value: item.id,
                          child: Text(item.title, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => hypothesisId = value),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      try {
        final now = DateTime.now().toUtc();
        final id =
            'ev_${now.microsecondsSinceEpoch}_${Random.secure().nextInt(1 << 24).toRadixString(16)}';
        await _evidenceRepo.create(
          hypothesisId: hypothesisId,
          evidence: ResearchEvidence(
            id: id,
            title: titleController.text.trim(),
            summary: summaryController.text.trim(),
            source: sourceController.text.trim(),
            sourceType: sourceType,
            retrievedAt: now,
          ),
        );
        await _loadAll();
      } catch (error) {
        _showMessage('Failed to record evidence: $error');
      }
    }
    titleController.dispose();
    summaryController.dispose();
    sourceController.dispose();
  }

  void _runCorroborationCheck() {
    setState(() {
      _corroborationReport = _corroborationAnalyzer.analyze(_evidence);
    });
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Discovery Workspace'),
          actions: [
            IconButton(
              tooltip: 'Refresh',
              onPressed: _loadAll,
              icon: const Icon(Icons.refresh),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Experiments & Hypotheses'),
              Tab(text: 'Evidence'),
              Tab(text: 'Contradictions & Syntheses'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(child: Text('Error: $_error'))
            : TabBarView(
                children: [
                  _buildExperimentsAndHypothesesTab(),
                  _buildEvidenceTab(),
                  _buildConflictsAndSynthesesTab(),
                ],
              ),
      ),
    );
  }

  Widget _buildExperimentsAndHypothesesTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _createExperimentDialog,
              icon: const Icon(Icons.science_outlined),
              label: const Text('New Experiment'),
            ),
            OutlinedButton.icon(
              onPressed: _createHypothesisDialog,
              icon: const Icon(Icons.lightbulb_outline),
              label: const Text('New Hypothesis'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Experiments (${_experiments.length})',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (_experiments.isEmpty)
          const Text(
            'No experiments recorded.',
            style: TextStyle(color: Color(0xFF87988F)),
          ),
        for (final exp in _experiments)
          Card(
            color: const Color(0xFF141E1B),
            child: ListTile(
              title: Text(exp.title),
              subtitle: Text('${exp.status} • ${exp.researchQuestion}'),
            ),
          ),
        const SizedBox(height: 16),
        Text(
          'Hypotheses (${_hypotheses.length})',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (_hypotheses.isEmpty)
          const Text(
            'No hypotheses recorded.',
            style: TextStyle(color: Color(0xFF87988F)),
          ),
        for (final hyp in _hypotheses)
          Card(
            color: const Color(0xFF141E1B),
            child: ListTile(
              title: Text(hyp.title),
              subtitle: Text('${hyp.status} • ${hyp.statement}'),
            ),
          ),
      ],
    );
  }

  Widget _buildEvidenceTab() {
    final report = _corroborationReport;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _createEvidenceDialog,
              icon: const Icon(Icons.note_add_outlined),
              label: const Text('Record Evidence'),
            ),
            OutlinedButton.icon(
              onPressed: _runCorroborationCheck,
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('Analyze Corroboration'),
            ),
          ],
        ),
        if (report != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF141E1B),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF263630)),
            ),
            child: Text(
              'Corroboration report: ${report.inputRecordCount} record(s), '
              '${report.distinctReferenceCount} distinct reference(s), '
              '${report.duplicateGroups.length} duplicate group(s), '
              '${report.possibleSyndications.length} possible syndication(s), '
              '${report.untraceableEvidenceIds.length} untraceable.',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Text(
          'Evidence Records (${_evidence.length})',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        for (final item in _evidence)
          Card(
            color: const Color(0xFF141E1B),
            child: ListTile(
              title: Text(item.title),
              subtitle: Text(
                '${item.sourceType} • ${item.source}\n'
                'Assessment: ${item.assessment?.disposition ?? 'unassessed'}',
              ),
              isThreeLine: true,
            ),
          ),
      ],
    );
  }

  Widget _buildConflictsAndSynthesesTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Evidence Contradictions (${_contradictions.length})',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (_contradictions.isEmpty)
          const Text(
            'No contradictions recorded.',
            style: TextStyle(color: Color(0xFF87988F)),
          ),
        for (final conflict in _contradictions)
          Card(
            color: const Color(0xFF141E1B),
            child: ListTile(
              title: Text('${conflict.status}: ${conflict.description}'),
              subtitle: Text(
                '${conflict.firstEvidenceId} vs ${conflict.secondEvidenceId}',
              ),
            ),
          ),
        const SizedBox(height: 16),
        Text(
          'Persisted Syntheses (${_syntheses.length})',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (_syntheses.isEmpty)
          const Text(
            'Run a research cycle in Reasoning Laboratory to generate and persist syntheses.',
            style: TextStyle(color: Color(0xFF87988F)),
          ),
        for (final syn in _syntheses)
          Card(
            color: const Color(0xFF141E1B),
            child: ListTile(
              title: Text('Synthesis ${syn.id}'),
              subtitle: Text('Session: ${syn.sessionId} • Method: ${syn.methodVersion}'),
            ),
          ),
      ],
    );
  }
}
