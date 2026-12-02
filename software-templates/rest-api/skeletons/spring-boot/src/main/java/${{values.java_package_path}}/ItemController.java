package ${{values.java_package_name}};

import java.net.URI;
import java.util.Collection;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;

import jakarta.validation.Valid;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

/** CRUD for items, kept in memory (they are gone after a restart). */
@RestController
@RequestMapping("/api/items")
public class ItemController {

	private final Map<Long, Item> items = new ConcurrentHashMap<>();
	private final AtomicLong nextId = new AtomicLong();

	public ItemController() {
		add(new Item(null, "Coffee mug", "White, 300 ml"));
		add(new Item(null, "Notebook", "A5, dotted"));
	}

	private Item add(Item item) {
		Item stored = item.withId(nextId.incrementAndGet());
		items.put(stored.id(), stored);
		return stored;
	}

	private static ResponseStatusException notFound() {
		return new ResponseStatusException(HttpStatus.NOT_FOUND);
	}

	@GetMapping
	public Collection<Item> list() {
		return items.values();
	}

	@GetMapping("/{id}")
	public Item get(@PathVariable long id) {
		Item item = items.get(id);
		if (item == null) {
			throw notFound();
		}
		return item;
	}

	@PostMapping
	public ResponseEntity<Item> create(@Valid @RequestBody Item item) {
		Item stored = add(item);
		return ResponseEntity.created(URI.create("/api/items/" + stored.id())).body(stored);
	}

	@PutMapping("/{id}")
	public Item update(@PathVariable long id, @Valid @RequestBody Item item) {
		if (!items.containsKey(id)) {
			throw notFound();
		}
		Item stored = item.withId(id);
		items.put(id, stored);
		return stored;
	}

	@DeleteMapping("/{id}")
	public ResponseEntity<Void> delete(@PathVariable long id) {
		if (items.remove(id) == null) {
			throw notFound();
		}
		return ResponseEntity.noContent().build();
	}
}
