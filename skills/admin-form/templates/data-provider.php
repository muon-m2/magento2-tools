<?php
/**
 * Adminhtml form data provider for {Vendor}\{Module} entity {Entity}.
 * Target: {Vendor}/{Module}/Model/{Entity}/DataProvider.php
 *
 * Feeds the {entity}_form UI component. getData() returns [ $id => [field => value] ] keyed by
 * the entity primary id (flat fields), not the grid shape: do not use this class for a listing.
 * DataPersistorInterface repopulates the New screen and a failed save. For the modifier surface,
 * extend ModifierPoolDataProvider instead and wire the pool via di-modifier-pool.xml.
 */
declare(strict_types=1);

namespace {Vendor}\{Module}\Model\{Entity};

use Magento\Framework\App\Request\DataPersistorInterface;
use Magento\Ui\DataProvider\AbstractDataProvider;
use {Vendor}\{Module}\Model\ResourceModel\{Entity}\CollectionFactory;

/**
 * Form data provider for the {Entity} edit form.
 */
class DataProvider extends AbstractDataProvider
{
    /**
     * @var array<int|string, array<string, mixed>>|null
     */
    private ?array $loadedData = null;

    /**
     * @param string $name
     * @param string $primaryFieldName
     * @param string $requestFieldName
     * @param \{Vendor}\{Module}\Model\ResourceModel\{Entity}\CollectionFactory $collectionFactory
     * @param \Magento\Framework\App\Request\DataPersistorInterface $dataPersistor
     * @param mixed[] $meta
     * @param mixed[] $data
     */
    public function __construct(
        string $name,
        string $primaryFieldName,
        string $requestFieldName,
        CollectionFactory $collectionFactory,
        private readonly DataPersistorInterface $dataPersistor,
        array $meta = [],
        array $data = []
    ) {
        $this->collection = $collectionFactory->create();
        parent::__construct($name, $primaryFieldName, $requestFieldName, $meta, $data);
    }

    /**
     * Get form data keyed by entity id.
     *
     * A failed save of a new record is keyed by '' because the form looks its data up by the id
     * request parameter, which the New screen does not have.
     *
     * @return array<int|string, array<string, mixed>>
     */
    public function getData(): array
    {
        if ($this->loadedData !== null) {
            return $this->loadedData;
        }

        $this->loadedData = [];
        foreach ($this->collection->getItems() as $item) {
            $this->loadedData[(int) $item->getId()] = $item->getData();
        }

        $persisted = $this->dataPersistor->get('{vendor_lower}_{module_lower}_{entity}');
        if (is_array($persisted) && $persisted !== []) {
            $id = (int) ($persisted['{entity}_id'] ?? 0);
            $this->loadedData[$id > 0 ? $id : ''] = $persisted;
            $this->dataPersistor->clear('{vendor_lower}_{module_lower}_{entity}');
        }

        return $this->loadedData;
    }
}
