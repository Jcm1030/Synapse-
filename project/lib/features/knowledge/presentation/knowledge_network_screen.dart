import 'package:flutter/material.dart';

import '../../../shared/models/evidence_contradiction.dart';
import '../../../shared/models/knowledge_claim_evidence_link.dart';
import '../../../shared/models/knowledge_claim_hypothesis_link.dart';
import '../../../shared/models/knowledge_claim_review.dart';
import '../../../shared/models/knowledge_edge.dart';
import '../../../shared/models/knowledge_node.dart';
import '../../research/data/evidence_contradiction_repository.dart';
import '../data/knowledge_claim_evidence_link_repository.dart';
import '../data/knowledge_claim_review_repository.dart';
import '../data/knowledge_edge_repository.dart';
import '../data/knowledge_repository.dart';

/// Interactive browser and audited review workspace for SYNAPSE's knowledge graph.
class KnowledgeNetworkScreen extends StatefulWidget {
  const KnowledgeNetworkScreen({super.key});

  @override
  State<KnowledgeNetworkScreen> createState() => _KnowledgeNetworkScreenState();
}

class _KnowledgeNetworkScreenState extends State<KnowledgeNetworkScreen> {
  final KnowledgeRepository _knowledgeRepository = KnowledgeRepository();
  final KnowledgeEdgeRepository _edgeRepository = KnowledgeEdgeRepository();
  final KnowledgeClaimReviewRepository _reviewRepository =
      KnowledgeClaimReviewRepository();
  final KnowledgeClaimEvidenceLinkRepository _linkRepository =
      KnowledgeClaimEvidenceLinkRepository();
  final EvidenceContradictionRepository _contradictionRepository =
      EvidenceContradictionRepository();
  final TextEditingController _searchController = TextEditingController();

  List<KnowledgeNode> _nodes = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadNodes();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadNodes() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final query = _searchController.text.trim();
      final nodes = query.isEmpty
          ? await _knowledgeRepository.getAll(limit: 200)
          : await _knowledgeRepository.search(query);
      if (!mounted) return;
      setState(() {
        _nodes = nodes;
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

  Future<void> _showCreateNodeDialog() async {
    final titleController = TextEditingController();
    final contentController = TextEditingController();
    var nodeType = 'claim';

    final created = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('New Knowledge Node'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleController,
                  decoration: const InputDecoration(
                    labelText: 'Title / Claim',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: nodeType,
                  decoration: const InputDecoration(
                    labelText: 'Node type',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'claim', child: Text('claim')),
                    DropdownMenuItem(value: 'concept', child: Text('concept')),
                    DropdownMenuItem(value: 'fact', child: Text('fact')),
                    DropdownMenuItem(value: 'method', child: Text('method')),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => nodeType = value);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: contentController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Content / Scope',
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
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (created == true) {
      try {
        await _knowledgeRepository.create(
          title: titleController.text,
          content: contentController.text,
          nodeType: nodeType,
          verificationStatus: 'unverified',
        );
        await _loadNodes();
      } catch (error) {
        _showMessage('Could not create node: $error');
      }
    }
    titleController.dispose();
    contentController.dispose();
  }

  Future<void> _openNodeDetails(KnowledgeNode node) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF101816),
      builder: (_) => _KnowledgeNodeDetailSheet(
        node: node,
        allNodes: _nodes,
        edgeRepository: _edgeRepository,
        reviewRepository: _reviewRepository,
        linkRepository: _linkRepository,
        contradictionRepository: _contradictionRepository,
        onChanged: _loadNodes,
      ),
    );
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Knowledge Network'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loadNodes,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showCreateNodeDialog,
        icon: const Icon(Icons.add),
        label: const Text('Add Node'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _searchController,
                onSubmitted: (_) => _loadNodes(),
                decoration: InputDecoration(
                  hintText: 'Search claims, concepts, content…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _searchController.clear();
                      _loadNodes();
                    },
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'Failed to load knowledge nodes: $_error',
                          style: const TextStyle(color: Color(0xFFFFB8A8)),
                        ),
                      ),
                    )
                  : _nodes.isEmpty
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No knowledge nodes stored yet. Add a claim or concept to start the graph.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Color(0xFF87988F)),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 84),
                      itemCount: _nodes.length,
                      itemBuilder: (context, index) {
                        final node = _nodes[index];
                        return Card(
                          color: const Color(0xFF141E1B),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(color: Color(0xFF263630)),
                          ),
                          child: ListTile(
                            onTap: () => _openNodeDetails(node),
                            title: Text(
                              node.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (node.content.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    node.content,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFF87988F),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    _StatusChip(label: node.nodeType),
                                    _StatusChip(
                                      label: node.verificationStatus,
                                      accent: node.verificationStatus == 'verified'
                                          ? const Color(0xFF72E0C1)
                                          : node.verificationStatus == 'contested'
                                          ? const Color(0xFFFFB8A8)
                                          : const Color(0xFFE5B879),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            trailing: const Icon(
                              Icons.chevron_right,
                              color: Color(0xFF71847B),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KnowledgeNodeDetailSheet extends StatefulWidget {
  const _KnowledgeNodeDetailSheet({
    required this.node,
    required this.allNodes,
    required this.edgeRepository,
    required this.reviewRepository,
    required this.linkRepository,
    required this.contradictionRepository,
    required this.onChanged,
  });

  final KnowledgeNode node;
  final List<KnowledgeNode> allNodes;
  final KnowledgeEdgeRepository edgeRepository;
  final KnowledgeClaimReviewRepository reviewRepository;
  final KnowledgeClaimEvidenceLinkRepository linkRepository;
  final EvidenceContradictionRepository contradictionRepository;
  final Future<void> Function() onChanged;

  @override
  State<_KnowledgeNodeDetailSheet> createState() =>
      _KnowledgeNodeDetailSheetState();
}

class _KnowledgeNodeDetailSheetState extends State<_KnowledgeNodeDetailSheet> {
  List<KnowledgeEdge> _edges = const [];
  List<KnowledgeClaimReview> _reviews = const [];
  List<KnowledgeClaimEvidenceLink> _evidenceLinks = const [];
  List<KnowledgeClaimHypothesisLink> _hypothesisLinks = const [];
  List<EvidenceContradiction> _contradictions = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.edgeRepository.getForNode(widget.node.id),
        widget.reviewRepository.getHistory(widget.node.id),
        widget.linkRepository.getForClaim(widget.node.id),
        widget.linkRepository.getHypothesesForClaim(widget.node.id),
        widget.contradictionRepository.getForKnowledgeNode(widget.node.id),
      ]);
      if (!mounted) return;
      setState(() {
        _edges = results[0] as List<KnowledgeEdge>;
        _reviews = results[1] as List<KnowledgeClaimReview>;
        _evidenceLinks = results[2] as List<KnowledgeClaimEvidenceLink>;
        _hypothesisLinks = results[3] as List<KnowledgeClaimHypothesisLink>;
        _contradictions = results[4] as List<EvidenceContradiction>;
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

  Future<void> _addEdgeDialog() async {
    final targets = widget.allNodes
        .where((item) => item.id != widget.node.id)
        .toList(growable: false);
    if (targets.isEmpty) {
      _showMessage('Add at least one other knowledge node to link.');
      return;
    }

    var targetId = targets.first.id;
    final relationController = TextEditingController(text: 'relates_to');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Add Directed Relationship'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: targetId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Target node',
                  border: OutlineInputBorder(),
                ),
                items: targets
                    .map(
                      (item) => DropdownMenuItem(
                        value: item.id,
                        child: Text(item.title, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(growable: false),
                onChanged: (value) {
                  if (value != null) setDialogState(() => targetId = value);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: relationController,
                decoration: const InputDecoration(
                  labelText: 'Relation type',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Create Edge'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) {
      try {
        await widget.edgeRepository.create(
          sourceNodeId: widget.node.id,
          targetNodeId: targetId,
          relationType: relationController.text,
        );
        await _loadDetails();
      } catch (error) {
        _showMessage('Edge rejected: $error');
      }
    }
    relationController.dispose();
  }

  Future<void> _reviewClaimDialog() async {
    var status = KnowledgeClaimReview.supported;
    final reviewerController = TextEditingController(text: 'local_reviewer');
    final rationaleController = TextEditingController();
    final synthesisController = TextEditingController();

    final submitted = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Submit Audited Claim Review'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: status,
                  decoration: const InputDecoration(
                    labelText: 'New status',
                    border: OutlineInputBorder(),
                  ),
                  items: KnowledgeClaimReview.validStatuses
                      .map(
                        (item) => DropdownMenuItem(
                          value: item,
                          child: Text(item),
                        ),
                      )
                      .toList(growable: false),
                  onChanged: (value) {
                    if (value != null) setDialogState(() => status = value);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reviewerController,
                  decoration: const InputDecoration(
                    labelText: 'Reviewer label',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: synthesisController,
                  decoration: const InputDecoration(
                    labelText: 'Synthesis ID (required for supported/verified)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: rationaleController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Rationale',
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
              child: const Text('Record Review'),
            ),
          ],
        ),
      ),
    );

    if (submitted == true) {
      try {
        final synId = synthesisController.text.trim();
        await widget.reviewRepository.review(
          knowledgeNodeId: widget.node.id,
          newStatus: status,
          rationale: rationaleController.text,
          reviewedBy: reviewerController.text,
          synthesisId: synId.isEmpty ? null : synId,
        );
        await widget.onChanged();
        await _loadDetails();
      } catch (error) {
        _showMessage('Review rejected: $error');
      }
    }
    reviewerController.dispose();
    rationaleController.dispose();
    synthesisController.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      maxChildSize: 0.94,
      builder: (context, scrollController) => Padding(
        padding: const EdgeInsets.all(20),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Text('Error: $_error')
            : ListView(
                controller: scrollController,
                children: [
                  Text(
                    widget.node.title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'ID: ${widget.node.id} • Status: ${widget.node.verificationStatus}',
                    style: const TextStyle(
                      color: Color(0xFF8FA69D),
                      fontSize: 11,
                    ),
                  ),
                  if (widget.node.content.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(widget.node.content),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _addEdgeDialog,
                        icon: const Icon(Icons.share, size: 18),
                        label: const Text('Add Edge'),
                      ),
                      FilledButton.icon(
                        onPressed: _reviewClaimDialog,
                        icon: const Icon(Icons.verified_user_outlined, size: 18),
                        label: const Text('Review Claim'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Relationships (${_edges.length})',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final edge in _edges)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${edge.relationType} (${edge.confidence.toStringAsFixed(2)})'),
                      subtitle: Text('${edge.sourceNodeId} → ${edge.targetNodeId}'),
                    ),
                  const Divider(),
                  Text(
                    'Evidence & Hypothesis Provenance (${_evidenceLinks.length} evidence, ${_hypothesisLinks.length} hypotheses)',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final link in _evidenceLinks)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${link.relation}: ${link.evidenceId}'),
                      subtitle: Text('Synthesis: ${link.synthesisId}'),
                    ),
                  const Divider(),
                  Text(
                    'Contradictions (${_contradictions.length})',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final conflict in _contradictions)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${conflict.status}: ${conflict.description}'),
                      subtitle: Text(
                        '${conflict.firstEvidenceId} vs ${conflict.secondEvidenceId}',
                      ),
                    ),
                  const Divider(),
                  Text(
                    'Audit Review History (${_reviews.length})',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final review in _reviews)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${review.previousStatus} → ${review.newStatus}'),
                      subtitle: Text(
                        'By ${review.reviewedBy}: ${review.rationale}',
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    this.accent = const Color(0xFF8FA69D),
  });

  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: accent,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
