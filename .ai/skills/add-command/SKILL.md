---
name: add-command
description: Add a CQRS write command + handler + functional test to an existing bounded context. Triggers on "add command", "new command", "scaffold command".
---

# Add Command

Add a Symfony Messenger command and handler to an existing bounded context.

## Workflow

1. **Identify the context and aggregate**. The command must live inside an existing bounded context.
2. **Name the command** in imperative form: `CreateNote`, `UpdateNote`, `ArchiveSubscription`. Suffix: `Command`.
3. **Generate the files**:

```
apps/api/src/<Context>/Application/<Verb>/
├── <Verb>Command.php           ← final readonly, implements Shared\Domain\Bus\Command\Command
└── <Verb>CommandHandler.php    ← implements Shared\Domain\Bus\Command\CommandHandler
```

The Application layer is grouped **by use case, not by trigger** — one folder per action, no
`Command/`/`Query/` grouping. This folder may also hold a `<Verb>QueryHandler` or a
`DomainEventSubscriber` (`/add-event-subscriber`) that drives the same use case. For a
non-trivial write, extract a `<Verb>UseCase` service the handler delegates to (see the User
context) so an event subscriber can reuse it.

4. **Wire dependencies**: inject domain repositories + clock + transaction interface from `shared-kernel-php`. NEVER inject Doctrine directly.
5. **Validate inputs at value-object construction** inside the command class constructor.
6. **Emit a domain event** if the command changes state. The aggregate records it via `$this->record(new ...)`; the handler drains via `pullDomainEvents()` and dispatches to the event bus.
7. **Add a functional test** — one class per scenario, named `It<Scenario>Test`, under `apps/api/tests/Functional/<Context>/Application/<Verb>/`, extending an abstract `Base<Verb>Test`. It's AAA (`arrange/act/assert`, enforced by `FunctionalTestCase`): `arrange()` builds fixtures, `act()` dispatches the command through the `CommandBus` (no page object — handler tests exercise the bus, not HTTP), `assert()` checks repository state / a `SpyEventBus`. Only `It*Test` classes are collected. Write only the scenarios `.ai/qa/AGENTS.md` → *What earns a test* names — one validation test per endpoint, never one per field — and set the new count in `ops/ci/test-budget.env`.
8. **Run `make test-api`** to confirm.

## Command Template

```php
<?php

declare(strict_types=1);

namespace App\<Context>\Application\<Verb>;

use App\Shared\Domain\Bus\Command\Command;

final readonly class <Verb>Command implements Command
{
    public function __construct(
        public string $id,
        public string $title,
        // ...
    ) {
    }
}
```

## Handler Template

```php
<?php

declare(strict_types=1);

namespace App\<Context>\Application\<Verb>;

use App\<Context>\Domain\<Aggregate>;
use App\<Context>\Domain\<Aggregate>Id;
use App\<Context>\Domain\<Aggregate>Repository;
use App\Shared\Domain\Bus\Command\CommandHandler;
use App\Shared\Domain\Bus\Event\EventBus;

final readonly class <Verb>CommandHandler implements CommandHandler
{
    public function __construct(
        private <Aggregate>Repository $repository,
        private EventBus $eventBus,
    ) {
    }

    public function __invoke(<Verb>Command $command): void
    {
        $aggregate = <Aggregate>::create(
            <Aggregate>Id::fromString($command->id),
            // …value-object construction validates inputs
        );

        $this->repository->save($aggregate);
        $this->eventBus->publish(...$aggregate->pullDomainEvents());
    }
}
```

## Rules

- **Commands are imperative**. Past-tense names are for events, not commands.
- **`final readonly`** on the command class.
- **No Doctrine in handlers** — only domain interfaces.
- **One aggregate per transaction**. If your command needs to touch two aggregates, split into two commands and chain via events.
- **Cross-context ID references**: if the command carries the ID of an entity from another bounded context (e.g. `userId`), define a local value object for it in `<Context>\Domain\ValueObject\` with a context-appropriate name (e.g. `OwnerId`, not `UserId`). Extend the shared-kernel `Jperdior\SharedKernel\Domain\ValueObject\Uuid`. Never import the other context's ID type — that couples the domain layers.
- **Idempotency**: design for retries. The same command applied twice MUST produce the same outcome (or fail cleanly).
- **Auto-tagging**: `_instanceof: App\Shared\Domain\Bus\Command\CommandHandler` in `config/services.yaml` wires this to the `command.bus` Messenger transport. Never tag manually.

## Cross-context data in handlers

When a handler (or a use case it drives) needs data owned by **another bounded context** — e.g.
validating input against, or confirming the existence of, an entity that lives elsewhere — dispatch
that context's **published CQRS message** through the bus. A context's `*Command` / `*Query` and
their Response DTOs are cross-importable (`deptrac`'s `PublicMessage` layer); its aggregates,
repositories, value objects, and executable Application classes (`*Handler`/`*UseCase`/`*Subscriber`)
are **not**. So:

- ✅ **From the Application layer** (your use case or handler), inject `QueryBus`/`CommandBus` and
  dispatch the other context's `*Query`/`*Command` — e.g.
  `$this->queryBus->ask(new GetCustomerQuery($customerId, $tenantId))`. You import the message + its
  Response DTO, never the other context's handler. This is the default, simplest approach.
- ❌ Never import the other context's `Domain\` types (aggregate, repository, VO) or its executable
  Application classes.
- ❌ Never inject `QueryBus` into a **Domain** service or aggregate — the domain layer stays
  framework-free. When cross-context logic must live in the **Domain** layer, use the **Provider
  pattern** below to keep it pure and unit-testable.

### The Provider pattern (keep the Domain layer pure)

Use this when the cross-context read feeds a **domain** rule (a domain service / factory), so the
domain never sees `QueryBus` or another context's message:

1. **Declare a domain interface** in *your* context's `Domain\` layer, expressed entirely in your own types:
   ```php
   // App\<Context>\Domain\<OtherContext>DefinitionProvider.php
   interface <OtherContext>DefinitionProvider
   {
       public function get(<OtherContext>Id $id): <OtherContext>Definitions;
   }
   ```
   `<OtherContext>Definitions` (and any supporting value objects) also live in `<Context>\Domain\` — they are *your* context's projection of what it needs to know about the other one.

2. **Put the logic that uses it in a Domain Service** under `Domain\Service\`, depending only on the interface:
   ```php
   // App\<Context>\Domain\Service\<Aggregate>Factory.php
   final class <Aggregate>Factory
   {
       public function __construct(private readonly <OtherContext>DefinitionProvider $provider) {}
   }
   ```

3. **Implement the interface in Infrastructure**, where using `QueryBus` is allowed:
   ```php
   // App\<Context>\Infrastructure\<OtherContext>\QueryBus<OtherContext>DefinitionProvider.php
   final class QueryBus<OtherContext>DefinitionProvider implements <OtherContext>DefinitionProvider
   {
       public function __construct(private readonly QueryBus $queryBus) {}

       public function get(<OtherContext>Id $id): <OtherContext>Definitions
       {
           $response = $this->queryBus->ask(new Get<OtherContext>Query(id: $id->value()));
           // map the response DTO → your own domain type
           return new <OtherContext>Definitions(/* … */);
       }
   }
   ```

4. **Wire the alias** in `config/services.yaml`:
   ```yaml
   App\<Context>\Domain\<OtherContext>DefinitionProvider:
       alias: App\<Context>\Infrastructure\<OtherContext>\QueryBus<OtherContext>DefinitionProvider
   ```

5. **Handlers stay thin** — inject the domain service, not the provider directly.

Why it matters: the domain is unit-testable with a stub provider (no `QueryBus`, no Symfony, no DB); cross-context validation lives in the domain where it belongs; and the QueryBus mechanism stays an infrastructure detail the domain never sees. The Infrastructure implementation legally imports the other context's `Get<OtherContext>Query` + Response — both `PublicMessage` classes. For a plain Application-layer read (no domain rule involved), skip the indirection and dispatch the query straight from your use case.

## Output

```
✅ Command added: <Context>/<Verb>
   Files: 2 (+ 1 test)
   Bus: command.bus
   Wiring: auto-tagged via _instanceof
   Next: /add-route to expose it via HTTP
```
